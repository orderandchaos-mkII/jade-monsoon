"""On-Policy Teacher-Rollout Distillation: distills Desktop JadeMonsoonTeacher (2.67M params)
into compact JadeMonsoonStudent (~105K params) and exports a ~210 KB .jmnet binary file
for zero-dependency pure-GDScript Desktop & WebAssembly inference (src/ai/DistilledNeuralAI.gd).
"""

from __future__ import annotations

import argparse
import math
import os
import random
import struct
import time
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from torch.distributions import Categorical
from torch.utils.data import DataLoader, Dataset

from eval_arena import DECK_NAMES, load_teacher_checkpoint
from model import JadeMonsoonStudent, JadeMonsoonTeacher, count_parameters
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W, ParallelGodotEnv, StepObs
from train_bc import LengthBucketBatchSampler

JMNT_MAGIC = b"JMNT"
JMNT_VERSION = 1

STUDENT_TENSOR_ORDER = [
    "state_fc1.weight", "state_fc1.bias",
    "state_fc2.weight", "state_fc2.bias",
    "act_fc1.weight",   "act_fc1.bias",
    "ctx_fc.weight",    "ctx_fc.bias",
    "head_fc1.weight",  "head_fc1.bias",
    "head_fc2.weight",  "head_fc2.bias",
    "val_fc1.weight",   "val_fc1.bias",
    "val_fc2.weight",   "val_fc2.bias",
]


def export_jmnet(student: JadeMonsoonStudent, out_path: str, quant_int16: bool = True) -> int:
    """Exports JadeMonsoonStudent into compact little-endian .jmnet binary readable by DistilledNeuralAI.gd."""
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sd = {k: v.detach().cpu().float().contiguous().numpy() for k, v in student.state_dict().items()}
    qmode = 1 if quant_int16 else 0

    with open(out_path, "wb") as f:
        f.write(JMNT_MAGIC)
        f.write(
            struct.pack(
                "<6i",
                JMNT_VERSION,
                student.grid_c,
                student.global_dim,
                student.action_dim,
                student.hidden_dim,
                qmode,
            )
        )
        for name in STUDENT_TENSOR_ORDER:
            arr = sd[name].ravel().astype(np.float32)
            n = int(arr.size)
            if qmode == 0:
                f.write(struct.pack("<if", n, 1.0))
                f.write(arr.astype("<f4").tobytes())
            else:
                max_abs = float(np.max(np.abs(arr))) if n > 0 else 0.0
                scale = (max_abs / 32767.0) if max_abs > 1e-12 else 1.0
                q = np.clip(np.round(arr / scale), -32767, 32767).astype("<i2")
                f.write(struct.pack("<if", n, float(scale)))
                f.write(q.tobytes())

    return os.path.getsize(out_path)


class DistillDataset(Dataset):
    """RAM-compact Teacher soft-target dataset."""

    def __init__(
        self,
        grids: np.ndarray,
        globals_arr: np.ndarray,
        act_feats: List[np.ndarray],
        act_coords: List[np.ndarray],
        t_logits: List[np.ndarray],
        t_vals: np.ndarray,
    ):
        self.grids = grids
        self.globals = globals_arr
        self.act_feats = act_feats
        self.act_coords = act_coords
        self.t_logits = t_logits
        self.t_vals = t_vals

    def __len__(self) -> int:
        return len(self.act_feats)

    def __getitem__(self, idx: int):
        return (
            self.grids[idx],
            self.globals[idx],
            self.act_feats[idx],
            self.act_coords[idx],
            self.t_logits[idx],
            float(self.t_vals[idx]),
        )


def collate_distill(batch: list) -> Dict[str, torch.Tensor]:
    bsz = len(batch)
    max_a = max(item[2].shape[0] for item in batch)

    grids = torch.from_numpy(np.stack([item[0] for item in batch])).float()
    gvecs = torch.from_numpy(np.stack([item[1] for item in batch]))
    tvals = torch.tensor([item[5] for item in batch], dtype=torch.float32)

    af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
    ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
    tl = np.full((bsz, max_a), -1e9, dtype=np.float32)
    am = np.zeros((bsz, max_a), dtype=np.bool_)

    for i, item in enumerate(batch):
        na = item[2].shape[0]
        af[i, :na] = item[2].astype(np.float32)
        ac[i, :na] = item[3].astype(np.int64)
        tl[i, :na] = item[4].astype(np.float32)
        am[i, :na] = True

    return {
        "grid": grids,
        "global_vec": gvecs,
        "action_feats": torch.from_numpy(af),
        "action_coords": torch.from_numpy(ac),
        "t_logits": torch.from_numpy(tl),
        "t_val": tvals,
        "action_mask": torch.from_numpy(am),
    }


@torch.no_grad()
def collect_teacher_rollouts(
    teacher: JadeMonsoonTeacher,
    env: ParallelGodotEnv,
    device: torch.device,
    target_steps: int,
    seed: int = 7777,
) -> DistillDataset:
    """Collects on-policy Teacher soft logits across mixed Blitz + Standard games (Teacher vs Teacher & vs SkirmishAI)."""
    teacher.eval()
    rng = random.Random(seed)
    n_decks = env.num_decks
    t0 = time.time()

    grids_list: List[np.ndarray] = []
    globals_list: List[np.ndarray] = []
    af_list: List[np.ndarray] = []
    ac_list: List[np.ndarray] = []
    tl_list: List[np.ndarray] = []
    tv_list: List[float] = []

    match_counter = 0
    worker_temp: List[float] = [0.0] * env.n_workers

    def next_spec(w: int) -> Tuple[int, str, int, int, int, bool]:
        nonlocal match_counter
        match_counter += 1
        pr = "standard" if (match_counter % 2 == 0) else "blitz"
        d0 = rng.randrange(n_decks)
        d1 = rng.randrange(n_decks)
        r = rng.random()
        # 55% Teacher vs Teacher self-play, 45% Teacher vs SkirmishAI
        if r < 0.55:
            opp = 0
        else:
            opp = 1 if (match_counter % 2 == 0) else 2
        # Mild exploration on 35% of games so student also learns recovery from off-peak positions
        worker_temp[w] = 0.35 if (rng.random() < 0.35) else 0.0
        return (seed * 100 + match_counter * 31, pr, d0, d1, opp, False)

    active: Dict[int, StepObs] = {}
    init_obs = env.reset_many([next_spec(w) for w in range(env.n_workers)])
    for w, o in enumerate(init_obs):
        if not o.done:
            active[w] = o

    games_done = 0
    last_log = 0

    while len(af_list) < target_steps:
        w_list = list(active.keys())
        o_list = [active[w] for w in w_list]
        bsz = len(o_list)
        max_a = max(o.n_actions for o in o_list)

        grids = torch.from_numpy(np.stack([o.grid for o in o_list])).to(device)
        gvecs = torch.from_numpy(np.stack([o.global_vec for o in o_list])).to(device)
        af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
        ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
        am = np.zeros((bsz, max_a), dtype=np.bool_)
        for i, o in enumerate(o_list):
            na = o.n_actions
            af[i, :na] = o.action_feats
            ac[i, :na] = o.action_coords
            am[i, :na] = True

        out = teacher(
            grids,
            gvecs,
            torch.from_numpy(af).to(device),
            torch.from_numpy(ac).to(device),
            torch.from_numpy(am).to(device),
            critic_vec=None,
        )
        logits_cpu = out["logits"].float().cpu().numpy()
        vobs_cpu = out["v_obs"].float().cpu().tolist()

        acts: List[int] = []
        for i, (w, o) in enumerate(zip(w_list, o_list)):
            na = o.n_actions
            tl = logits_cpu[i, :na].copy()
            # Center logits per sample for fp16 storage stability
            tl -= float(np.max(tl))
            grids_list.append(o.grid.astype(np.float16))
            globals_list.append(o.global_vec.astype(np.float32))
            af_list.append(o.action_feats.astype(np.float16))
            ac_list.append(o.action_coords.astype(np.int16))
            tl_list.append(tl.astype(np.float16))
            tv_list.append(float(vobs_cpu[i]))

            temp = worker_temp[w]
            if temp <= 1e-5:
                acts.append(int(np.argmax(tl)))
            else:
                scaled = tl / temp
                probs = np.exp(scaled - np.max(scaled))
                probs /= probs.sum()
                acts.append(int(np.random.choice(na, p=probs)))

        next_list = env.step_many(w_list, acts, include_critic=False)
        active.clear()
        to_reset = []
        for w, nxt in zip(w_list, next_list):
            if nxt.done:
                games_done += 1
                to_reset.append((w, next_spec(w)))
            else:
                active[w] = nxt
        if to_reset:
            rfuts = [(w, env.pool.submit(env.workers[w].reset, *spec)) for w, spec in to_reset]
            for w, fut in rfuts:
                o = fut.result()
                if not o.done:
                    active[w] = o

        if len(af_list) - last_log >= 2500:
            last_log = len(af_list)
            dt = time.time() - t0
            print(f"  [collect] {len(af_list):,}/{target_steps:,} steps ({games_done} games) in {dt:.1f}s ({len(af_list)/dt:.0f} steps/s)", flush=True)

    dt = time.time() - t0
    print(f"[collect] Done: {len(af_list):,} Teacher soft-target steps across {games_done} games in {dt:.1f}s!", flush=True)
    return DistillDataset(
        grids=np.stack(grids_list),
        globals_arr=np.stack(globals_list),
        act_feats=af_list,
        act_coords=ac_list,
        t_logits=tl_list,
        t_vals=np.asarray(tv_list, dtype=np.float32),
    )


@torch.no_grad()
def eval_student_vs_opponent(
    student: JadeMonsoonStudent,
    env: ParallelGodotEnv,
    device: torch.device,
    num_pairs: int = 20,
    preset: str = "blitz",
    opp_teacher: JadeMonsoonTeacher | None = None,
    base_seed: int = 92000,
) -> Dict[str, float]:
    """Mirrored evaluation of JadeMonsoonStudent vs SkirmishAI (if opp_teacher is None) or vs Teacher."""
    student.eval()
    if opp_teacher is not None:
        opp_teacher.eval()
    t0 = time.time()
    n_decks = env.num_decks

    jobs: List[Tuple[int, str, int, int, int]] = []
    for i in range(num_pairs):
        seed = base_seed + i * 197 + 13
        d0 = i % n_decks
        d1 = (i * 3 + 1) % n_decks
        if d1 == d0:
            d1 = (d1 + 1) % n_decks
        if opp_teacher is None:
            jobs.append((seed, preset, d0, d1, 1))
            jobs.append((seed, preset, d1, d0, 2))
        else:
            jobs.append((seed, preset, d0, d1, 0))
            jobs.append((seed, preset, d1, d0, -1))  # -1 marks student=seat1 in H2H

    next_job = 0
    active_obs: Dict[int, StepObs] = {}
    active_job: Dict[int, Tuple[int, str, int, int, int]] = {}

    def start_job(w: int, job: Tuple[int, str, int, int, int]):
        seed, pr, d0, d1, tag = job
        active_job[w] = job
        opp_mode = tag if opp_teacher is None else 0
        return env.pool.submit(env.workers[w].reset, seed, pr, d0, d1, opp_mode, False)

    futs = []
    for w in range(min(env.n_workers, len(jobs))):
        j = jobs[next_job]
        next_job += 1
        futs.append((w, start_job(w, j)))

    wins = p0_w = p0_g = p1_w = p1_g = total = rounds_sum = stuck = 0

    def rec_done(w: int, obs: StepObs) -> None:
        nonlocal wins, p0_w, p0_g, p1_w, p1_g, total, rounds_sum, stuck
        tag = active_job[w][4]
        seat = (0 if tag == 1 else 1) if opp_teacher is None else (0 if tag == 0 else 1)
        if obs.winner < 0:
            stuck += 1
            return
        total += 1
        rounds_sum += obs.round_num
        won = obs.winner == seat
        if won:
            wins += 1
        if seat == 0:
            p0_g += 1
            if won:
                p0_w += 1
        else:
            p1_g += 1
            if won:
                p1_w += 1

    for w, fut in futs:
        o = fut.result()
        if o.done:
            rec_done(w, o)
        else:
            active_obs[w] = o

    def infer_batch(mdl, o_list: List[StepObs]) -> List[int]:
        bsz = len(o_list)
        max_a = max(o.n_actions for o in o_list)
        grids = torch.from_numpy(np.stack([o.grid for o in o_list])).to(device)
        gvecs = torch.from_numpy(np.stack([o.global_vec for o in o_list])).to(device)
        af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
        ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
        am = np.zeros((bsz, max_a), dtype=np.bool_)
        for i, o in enumerate(o_list):
            na = o.n_actions
            af[i, :na] = o.action_feats
            ac[i, :na] = o.action_coords
            am[i, :na] = True
        out = mdl(grids, gvecs, torch.from_numpy(af).to(device), torch.from_numpy(ac).to(device), torch.from_numpy(am).to(device))
        return [int(a) for a in out["logits"].float().argmax(dim=-1).cpu().tolist()]

    while active_obs:
        ws, os_list, wt, ot_list = [], [], [], []
        for w, o in active_obs.items():
            if opp_teacher is None:
                ws.append(w)
                os_list.append(o)
            else:
                seat = 0 if active_job[w][4] == 0 else 1
                if o.player_idx == seat:
                    ws.append(w)
                    os_list.append(o)
                else:
                    wt.append(w)
                    ot_list.append(o)
        step_w: List[int] = []
        step_a: List[int] = []
        if ws:
            step_w.extend(ws)
            step_a.extend(infer_batch(student, os_list))
        if wt:
            step_w.extend(wt)
            step_a.extend(infer_batch(opp_teacher, ot_list))

        next_list = env.step_many(step_w, step_a, include_critic=False)
        active_obs.clear()
        to_reset = []
        for w, nxt in zip(step_w, next_list):
            if nxt.done:
                rec_done(w, nxt)
                if next_job < len(jobs):
                    to_reset.append((w, jobs[next_job]))
                    next_job += 1
            else:
                active_obs[w] = nxt
        if to_reset:
            rfuts = [(w, start_job(w, j)) for w, j in to_reset]
            for w, fut in rfuts:
                o = fut.result()
                if o.done:
                    rec_done(w, o)
                else:
                    active_obs[w] = o

    wr = wins / max(1, total)
    wr_c = min(0.995, max(0.005, wr))
    elo = 400.0 * math.log10(wr_c / (1.0 - wr_c))
    return {
        "wins": wins,
        "games": total,
        "stuck": stuck,
        "win_rate": 100.0 * wr,
        "p0_win_rate": 100.0 * p0_w / max(1, p0_g),
        "p1_win_rate": 100.0 * p1_w / max(1, p1_g),
        "elo_diff": elo,
        "avg_rounds": rounds_sum / max(1, total),
        "elapsed_s": time.time() - t0,
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--teacher", type=str, required=True)
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--steps", type=int, default=160000, help="Teacher rollout steps to collect")
    p.add_argument("--epochs", type=int, default=20)
    p.add_argument("--batch-size", type=int, default=256)
    p.add_argument("--lr", type=float, default=1.5e-3)
    p.add_argument("--temp", type=float, default=1.5)
    p.add_argument("--hidden-dim", type=int, default=128)
    p.add_argument("--out-pt", type=str, default="checkpoints/student_best.pt")
    p.add_argument("--out-jmnet", type=str, default="checkpoints/neural_student.jmnet")
    p.add_argument("--seed", type=int, default=7777)
    args = p.parse_args()

    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    teacher, _ = load_teacher_checkpoint(args.teacher, device)
    student = JadeMonsoonStudent(hidden_dim=args.hidden_dim).to(device)
    print(
        f"[DISTILL] Teacher ({count_parameters(teacher):,} params) -> Student ({count_parameters(student):,} params, H={args.hidden_dim}) on {device}",
        flush=True,
    )

    env = ParallelGodotEnv(args.workers, args.godot, args.project)
    try:
        full_ds = collect_teacher_rollouts(teacher, env, device, target_steps=args.steps, seed=args.seed)
        n_total = len(full_ds)
        n_val = max(2048, int(n_total * 0.08))
        n_train = n_total - n_val

        train_ds = DistillDataset(
            full_ds.grids[:n_train], full_ds.globals[:n_train],
            full_ds.act_feats[:n_train], full_ds.act_coords[:n_train],
            full_ds.t_logits[:n_train], full_ds.t_vals[:n_train],
        )
        val_ds = DistillDataset(
            full_ds.grids[n_train:], full_ds.globals[n_train:],
            full_ds.act_feats[n_train:], full_ds.act_coords[n_train:],
            full_ds.t_logits[n_train:], full_ds.t_vals[n_train:],
        )
        del full_ds

        train_loader = DataLoader(
            train_ds,
            batch_sampler=LengthBucketBatchSampler([a.shape[0] for a in train_ds.act_feats], args.batch_size, True, args.seed),
            num_workers=0,
            pin_memory=(device.type == "cuda"),
            collate_fn=collate_distill,
        )
        val_loader = DataLoader(
            val_ds,
            batch_sampler=LengthBucketBatchSampler([a.shape[0] for a in val_ds.act_feats], args.batch_size * 2, False, args.seed + 1),
            num_workers=0,
            pin_memory=(device.type == "cuda"),
            collate_fn=collate_distill,
        )

        opt = torch.optim.AdamW(student.parameters(), lr=args.lr, weight_decay=1e-4)
        total_steps = args.epochs * len(train_loader)
        warmup = max(20, int(0.05 * total_steps))

        def lr_lambda(step: int) -> float:
            if step < warmup:
                return float(step + 1) / float(warmup)
            prog = float(step - warmup) / max(1.0, float(total_steps - warmup))
            return 0.05 + 0.95 * 0.5 * (1.0 + math.cos(math.pi * prog))

        sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
        T = args.temp
        best_agree = -1.0
        os.makedirs(os.path.dirname(os.path.abspath(args.out_pt)), exist_ok=True)

        for ep in range(1, args.epochs + 1):
            student.train()
            t0 = time.time()
            kl_sum = ce_sum = vmse_sum = 0.0
            nb = 0
            for batch in train_loader:
                grid = batch["grid"].to(device, non_blocking=True)
                gvec = batch["global_vec"].to(device, non_blocking=True)
                af = batch["action_feats"].to(device, non_blocking=True)
                ac = batch["action_coords"].to(device, non_blocking=True)
                am = batch["action_mask"].to(device, non_blocking=True)
                t_logits = batch["t_logits"].to(device, non_blocking=True)
                t_val = batch["t_val"].to(device, non_blocking=True)

                s_out = student(grid, gvec, af, ac, am)
                s_logits = s_out["logits"].float()

                t_logp_T = F.log_softmax(t_logits / T, dim=-1)
                t_p_T = t_logp_T.exp()
                s_logp_T = F.log_softmax(s_logits / T, dim=-1)
                safe_kl = torch.where(am, t_p_T * (t_logp_T - s_logp_T), torch.zeros_like(s_logits))
                kl = safe_kl.sum(dim=-1).mean() * (T * T)

                t_top1 = t_logits.argmax(dim=-1)
                s_logp = F.log_softmax(s_logits, dim=-1)
                ce_hard = -s_logp.gather(dim=-1, index=t_top1.unsqueeze(-1)).squeeze(-1).mean()
                vmse = F.mse_loss(s_out["v_obs"].float(), t_val)
                loss = kl + 0.25 * ce_hard + 0.5 * vmse

                opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(student.parameters(), 1.0)
                opt.step()
                sched.step()

                kl_sum += float(kl.item())
                ce_sum += float(ce_hard.item())
                vmse_sum += float(vmse.item())
                nb += 1

            # Validation
            student.eval()
            v_tot = v_top1 = v_top3 = 0
            v_kl_sum = v_mse_sum = 0.0
            with torch.no_grad():
                for batch in val_loader:
                    grid = batch["grid"].to(device, non_blocking=True)
                    gvec = batch["global_vec"].to(device, non_blocking=True)
                    af = batch["action_feats"].to(device, non_blocking=True)
                    ac = batch["action_coords"].to(device, non_blocking=True)
                    am = batch["action_mask"].to(device, non_blocking=True)
                    t_logits = batch["t_logits"].to(device, non_blocking=True)
                    t_val = batch["t_val"].to(device, non_blocking=True)

                    s_out = student(grid, gvec, af, ac, am)
                    s_logits = s_out["logits"].float()
                    t_top1 = t_logits.argmax(dim=-1)
                    bsz = t_top1.shape[0]
                    v_tot += bsz
                    v_top1 += int((s_logits.argmax(dim=-1) == t_top1).sum().item())
                    k = min(3, s_logits.shape[1])
                    v_top3 += int((s_logits.topk(k, dim=-1).indices == t_top1.unsqueeze(-1)).any(dim=-1).sum().item())

                    t_logp_T = F.log_softmax(t_logits / T, dim=-1)
                    t_p_T = t_logp_T.exp()
                    s_logp_T = F.log_softmax(s_logits / T, dim=-1)
                    safe_kl = torch.where(am, t_p_T * (t_logp_T - s_logp_T), torch.zeros_like(s_logits))
                    v_kl_sum += float(safe_kl.sum(dim=-1).sum().item()) * (T * T)
                    v_mse_sum += float(F.mse_loss(s_out["v_obs"].float(), t_val, reduction="sum").item())

            acc1 = 100.0 * v_top1 / max(1, v_tot)
            acc3 = 100.0 * v_top3 / max(1, v_tot)
            print(
                f"  Epoch {ep:02d}/{args.epochs:02d} ({time.time()-t0:4.1f}s) | "
                f"train kl={kl_sum/nb:.3f} ce={ce_sum/nb:.3f} | "
                f"val kl={v_kl_sum/v_tot:.3f} agree1={acc1:5.1f}% agree3={acc3:5.1f}% vmse={v_mse_sum/v_tot:.4f}",
                flush=True,
            )
            if acc1 > best_agree:
                best_agree = acc1
                torch.save(
                    {
                        "model_state": student.state_dict(),
                        "hidden_dim": args.hidden_dim,
                        "epoch": ep,
                        "val_agree1": acc1,
                        "val_agree3": acc3,
                    },
                    args.out_pt,
                )

        # Reload best student & export compact int16 .jmnet binary!
        best_ckpt = torch.load(args.out_pt, map_location=device, weights_only=False)
        student.load_state_dict(best_ckpt["model_state"])
        nbytes = export_jmnet(student, args.out_jmnet, quant_int16=True)
        print(
            f"\n[DISTILL] Best teacher agreement: {best_agree:.1f}% | Exported {args.out_jmnet} ({nbytes/1024:.1f} KB, int16)",
            flush=True,
        )

        # Benchmark distilled Student on Blitz (56g) & Standard (28g) vs SkirmishAI + H2H vs Teacher (28g)!
        for preset, pairs in [("blitz", 28), ("standard", 14)]:
            res = eval_student_vs_opponent(student, env, device, num_pairs=pairs, preset=preset, opp_teacher=None)
            print(
                f"[STUDENT vs SkirmishAI {preset}] {res['wins']}/{res['games']} ({res['win_rate']:.1f}%) | "
                f"P0={res['p0_win_rate']:.1f}% P1={res['p1_win_rate']:.1f}% | "
                f"Elo={res['elo_diff']:+.0f} | avg_rnd={res['avg_rounds']:.1f} | {res['elapsed_s']:.1f}s",
                flush=True,
            )
        h2h = eval_student_vs_opponent(student, env, device, num_pairs=14, preset="blitz", opp_teacher=teacher)
        print(
            f"[STUDENT vs TEACHER blitz] {h2h['wins']}/{h2h['games']} ({h2h['win_rate']:.1f}%) | "
            f"Elo={h2h['elo_diff']:+.0f} vs 2.67M Teacher | {h2h['elapsed_s']:.1f}s",
            flush=True,
        )
    finally:
        env.close()


if __name__ == "__main__":
    main()
