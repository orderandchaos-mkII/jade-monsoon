"""Distill teacher decisions into a new or existing desktop and WebAssembly student."""

from __future__ import annotations

import argparse
import math
import os
from pathlib import Path
import random
import time
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset

from eval_arena import (eval_model_vs_model, eval_vs_skirmish, load_policy, load_teacher_checkpoint,
                        order_logits, require_complete_eval, smoke_options)
from model import JadeMonsoonStudent, JadeMonsoonTeacher, count_parameters
from protocol import ACTION_DIM, COORD_DIM, PROTOCOL_VERSION, ParallelGodotEnv, StepObs, rollout_layout
from student_weights import export_jmnet, load_student
from train_bc import LengthBucketBatchSampler, split_sizes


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
    preset: str = "mixed",
) -> DistillDataset:
    """Collects on-policy Teacher soft logits across the selected maps (Teacher vs Teacher & vs SkirmishAI)."""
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
        pr, seat = rollout_layout(preset, match_counter)
        d0 = rng.randrange(n_decks)
        d1 = rng.randrange(n_decks)
        r = rng.random()
        # 55% Teacher vs Teacher self-play, 45% Teacher vs SkirmishAI
        if r < 0.55:
            opp = 0
        else:
            # Alternate seats independently of the alternating map.
            opp = 1 + seat
        # Mild exploration on 35% of games so student also learns recovery from off-peak positions
        worker_temp[w] = 0.35 if (rng.random() < 0.35) else 0.0
        return (seed * 100 + match_counter * 31, pr, d0, d1, opp, False)

    active: Dict[int, StepObs] = {}
    init_obs = env.reset_many([next_spec(w) for w in range(env.n_workers)])
    for w, o in enumerate(init_obs):
        if o.done:
            raise RuntimeError(f"Worker {w} finished at reset before a teacher decision")
        active[w] = o

    games_done = 0
    last_log = 0

    while len(af_list) < target_steps:
        w_list = list(active)[:target_steps - len(af_list)]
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
        options = smoke_options(o_list, max_a, device)
        logits = out["logits"].float()
        greedy = torch.tensor([worker_temp[w] <= 1e-5 for w in w_list], device=device)
        logits_cpu = torch.where(
            greedy[:, None], order_logits(logits, options, greedy=True), order_logits(logits, options)
        ).cpu().numpy()
        vobs_cpu = out["v_obs"].float().cpu().tolist()

        acts: List[int] = []
        for i, (w, o) in enumerate(zip(w_list, o_list)):
            na = o.n_actions
            tl = logits_cpu[i, :na].copy()
            tl -= float(np.max(tl))
            grids_list.append(o.grid.astype(np.float16))
            globals_list.append(o.global_vec.astype(np.float32))
            af_list.append(o.action_feats.astype(np.float16))
            ac_list.append(o.action_coords.astype(np.int16))
            # Keep fp16 targets finite without changing the sampling distribution.
            tl_list.append(np.maximum(tl, -80.0).astype(np.float16))
            tv_list.append(float(vobs_cpu[i]))

            temp = worker_temp[w]
            if temp <= 1e-5:
                acts.append(int(np.argmax(tl)))
            else:
                scaled = tl / temp
                probs = np.exp(scaled - np.max(scaled))
                probs /= probs.sum()
                acts.append(int(np.random.choice(na, p=probs)))

        if len(af_list) == target_steps:
            break
        next_list = env.step_many(w_list, acts, include_critic=False)
        active.clear()
        to_reset = []
        for w, nxt in zip(w_list, next_list):
            if nxt.done:
                if nxt.winner < 0:
                    raise RuntimeError(f"Worker {w} stalled during teacher rollout")
                games_done += 1
                to_reset.append((w, next_spec(w)))
            else:
                active[w] = nxt
        if to_reset:
            rfuts = [(w, env.pool.submit(env.workers[w].reset, *spec)) for w, spec in to_reset]
            for w, fut in rfuts:
                o = fut.result()
                if o.done:
                    raise RuntimeError(f"Worker {w} finished at reset before a teacher decision")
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


def initial_student(device: torch.device, checkpoint: str | None, hidden_dim: int = 128) -> JadeMonsoonStudent:
    if checkpoint is None:
        return JadeMonsoonStudent(hidden_dim=hidden_dim).to(device)
    student = load_policy(checkpoint, device)
    if not isinstance(student, JadeMonsoonStudent):
        raise ValueError(f"Expected a student checkpoint or .jmnet at {checkpoint}")
    return student


def epoch_paths(output: Path, keep: list[int], epochs: int) -> dict[int, Path]:
    """Retain only requested epochs for game tests independent of teacher agreement."""
    if any(not 1 <= ep <= epochs for ep in keep):
        raise ValueError("Each saved epoch must be between 1 and --epochs")
    return {ep: output.with_name(f"{output.stem}_epoch_{ep:03d}.pt") for ep in keep}


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--teacher", type=str, required=True)
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--preset", default="all", choices=["blitz", "standard", "campaign", "mixed", "all"])
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--steps", type=int, default=160000, help="Teacher rollout steps to collect")
    p.add_argument("--epochs", type=int, default=20)
    p.add_argument("--batch-size", type=int, default=256)
    p.add_argument("--lr", type=float, default=1.5e-3)
    p.add_argument("--temp", type=float, default=1.5)
    start = p.add_mutually_exclusive_group()
    start.add_argument("--hidden-dim", type=int, default=128, help="Width for a new student")
    start.add_argument("--init-ckpt", help="Continue distilling into an existing student .pt or .jmnet")
    p.add_argument("--out-pt", type=str, default="checkpoints/student_best.pt")
    p.add_argument("--out-jmnet", type=str, default="checkpoints/neural_student.jmnet")
    p.add_argument("--keep-epochs", type=int, nargs="+", default=[], help="Additional student snapshots for match tests")
    p.add_argument("--seed", type=int, default=7777)
    args = p.parse_args()
    if min(args.epochs, args.batch_size, args.workers) < 1 or args.steps < 2 or args.hidden_dim < 2:
        p.error("Use positive epochs, batch size and workers, with at least two steps and two hidden units")
    if not math.isfinite(args.temp) or args.temp <= 0:
        p.error("--temp must be positive and finite")
    if not math.isfinite(args.lr) or args.lr <= 0:
        p.error("--lr must be positive and finite")
    try:
        snapshots = epoch_paths(Path(args.out_pt), args.keep_epochs, args.epochs)
    except ValueError as exc:
        p.error(str(exc))
    names = (args.teacher, args.init_ckpt, args.out_pt, args.out_jmnet, *snapshots.values())
    paths = [Path(name).resolve() for name in names if name]
    if len(set(paths)) != len(paths):
        p.error("Use distinct paths for all inputs and outputs")

    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    teacher, _ = load_teacher_checkpoint(args.teacher, device)
    student = initial_student(device, args.init_ckpt, args.hidden_dim)
    print(
        f"[DISTILL] Teacher ({count_parameters(teacher):,} params) -> Student ({count_parameters(student):,} params, H={student.hidden_dim}) on {device}",
        flush=True,
    )

    env = ParallelGodotEnv(args.workers, args.godot, args.project)
    try:
        full_ds = collect_teacher_rollouts(teacher, env, device, target_steps=args.steps, seed=args.seed, preset=args.preset)
        n_train, n_val = split_sizes(len(full_ds))
        print(f"[DISTILL] train={n_train:,} val={n_val:,}", flush=True)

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
            batch_sampler=LengthBucketBatchSampler([a.shape[0] for a in train_ds.act_feats], args.batch_size, seed=args.seed),
            num_workers=0,
            pin_memory=(device.type == "cuda"),
            collate_fn=collate_distill,
        )
        val_loader = DataLoader(
            val_ds,
            batch_sampler=LengthBucketBatchSampler([a.shape[0] for a in val_ds.act_feats], args.batch_size * 2, seed=args.seed + 1),
            num_workers=0,
            pin_memory=(device.type == "cuda"),
            collate_fn=collate_distill,
        )

        opt = torch.optim.AdamW(student.parameters(), lr=args.lr, weight_decay=1e-4)
        total_steps = args.epochs * len(train_loader)
        warmup = min(total_steps, max(20, int(0.05 * total_steps)))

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
            kl_sum = ce_sum = 0.0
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
            if acc1 > best_agree or ep in snapshots:
                checkpoint = {
                    "model_state": student.state_dict(),
                    "protocol_version": PROTOCOL_VERSION,
                    "hidden_dim": student.hidden_dim,
                    "epoch": ep,
                    "val_agree1": acc1,
                    "val_agree3": acc3,
                }
                if acc1 > best_agree:
                    best_agree = acc1
                    torch.save(checkpoint, args.out_pt)
                if ep in snapshots:
                    torch.save(checkpoint, snapshots[ep])

        # Reload best student & export compact int16 .jmnet binary!
        best_ckpt = torch.load(args.out_pt, map_location=device, weights_only=True)
        student.load_state_dict(best_ckpt["model_state"])
        nbytes = export_jmnet(student, args.out_jmnet, quant_int16=True)
        print(
            f"\n[DISTILL] Best teacher agreement: {best_agree:.1f}% | Exported {args.out_jmnet} ({nbytes/1024:.1f} KB, int16)",
            flush=True,
        )

        # Evaluate the actual quantized weights rather than the uncompressed checkpoint.
        student = load_student(Path(args.out_jmnet)).to(device)
        pairs = env.num_decks
        # Use the same mirrored games as PPO's three-map development suite.
        for index, preset in enumerate(("blitz", "standard", "campaign")):
            res = eval_vs_skirmish(student, env, device, num_pairs=pairs, preset=preset, base_seed=91000 + index * 500)
            require_complete_eval(res, pairs)
            print(
                f"[STUDENT vs SkirmishAI {preset}] {res['wins']}/{res['games']} ({res['win_rate']:.1f}%) | "
                f"P0={res['p0_win_rate']:.1f}% P1={res['p1_win_rate']:.1f}% | "
                f"Elo={res['elo_vs_skirmish']:+.0f} | avg_rnd={res['avg_rounds']:.1f} | {res['elapsed_s']:.1f}s",
                flush=True,
            )
        # Keep the original student benchmark seeds for comparison across runs.
        h2h = eval_model_vs_model(student, teacher, env, device, num_pairs=14, preset="blitz", base_seed=92000, seed_pattern=(197, 13))
        require_complete_eval(h2h, 14)
        print(
            f"[STUDENT vs TEACHER blitz] {h2h['wins']}/{h2h['games']} ({h2h['win_rate']:.1f}%) | "
            f"Elo={h2h['elo_diff']:+.0f} vs 2.67M Teacher | {h2h['elapsed_s']:.1f}s",
            flush=True,
        )
    finally:
        env.close()


if __name__ == "__main__":
    main()
