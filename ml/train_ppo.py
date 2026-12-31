"""PPO self-play and league training for the teacher or the compact student.

Trains against a dynamic mix of:
  - Current self-play policy (both seats generate PPO data)
  - Historical policy checkpoints (prevents forgetting & cyclic drift)
  - Native headless SkirmishAI inside Godot (direct improvement benchmark)
  - Frozen Solo opponents using the game's actual weights and order selection
"""

from __future__ import annotations

import argparse
import copy
import math
import os
import random
import time
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from torch.distributions import Categorical

from eval_arena import (Policy, batch_infer_actions, eval_vs_skirmish, load_policy,
                        load_policy_checkpoint, order_logits, require_complete_eval, smoke_options)
from model import JadeMonsoonStudent, count_parameters, select_device, with_order_priors, with_range_priors
from protocol import (ACTION_DIM, COORD_DIM, PROTOCOL_VERSION, SOLO_RIVALS, ParallelGodotEnv,
                      StepObs, rollout_layout, solo_mode)
from student_weights import export_jmnet, load_student


def _solo_match(counts: Counter, preset: str, seat: int) -> tuple[str, int]:
    """Rotate styles independently per map and seat to avoid aliasing the map rotation."""
    index = counts[preset, seat] % len(SOLO_RIVALS)
    counts[preset, seat] += 1
    style = SOLO_RIVALS[index]
    return f"{style}_p{seat}", solo_mode(style, seat)


def _evaluation_policy(model: Policy, device: torch.device) -> Policy:
    """Select students on the weights that will actually run in the game."""
    if not isinstance(model, JadeMonsoonStudent):
        return model
    with TemporaryDirectory() as directory, torch.random.fork_rng(devices=[]):
        weights = Path(directory) / "student.jmnet"
        export_jmnet(model, str(weights))
        return load_student(weights).to(device)


@dataclass
class Transition:
    grid: np.ndarray           # float16 (42, 11, 16)
    global_vec: np.ndarray     # float32 (64,)
    critic_vec: np.ndarray     # float32 (40,)
    action_feats: np.ndarray   # float16 (A, 68)
    action_coords: np.ndarray  # int16   (A, 4)
    action: int
    logp: float
    v_critic: float
    reward: float = 0.0
    adv: float = 0.0
    ret: float = 0.0
    smoke_options: np.ndarray | None = None


def _minibatches(lengths: np.ndarray, batch_size: int) -> List[np.ndarray]:
    """Group similar action counts while retaining every transition once per epoch."""
    noisy = lengths + np.random.uniform(-3.0, 3.0, size=len(lengths))
    order = np.argsort(noisy, kind="mergesort")
    batches = [order[s : s + batch_size] for s in range(0, len(order), batch_size)]
    random.shuffle(batches)
    return batches


def _potential(obs: StepObs, seat: int) -> float:
    """Zero-sum bounded strategic potential for smooth credit assignment on every map."""
    hq_diff = (obs.hq0_hp - obs.hq1_hp) if seat == 0 else (obs.hq1_hp - obs.hq0_hp)
    # Global + privileged critic features are strictly canonicalized from `obs.player_idx`'s perspective!
    g = obs.global_vec
    c = obs.critic_vec
    sign = 1.0 if obs.player_idx == seat else -1.0
    vp_diff = float(g[7]) * sign                        # VP difference / actual map target
    grove_diff = float(g[35] - g[36]) * sign           # (my_groves - opp_groves) / 5
    pow_diff = float(g[33] - c[9]) * sign              # (my_true_power - opp_true_power) / 60
    col_diff = float(g[39] - c[13]) * sign             # (my_collectors - opp_collectors) / 5
    return (
        0.10 * vp_diff
        + 0.16 * float(hq_diff)
        + 0.05 * grove_diff
        + 0.04 * pow_diff
        + 0.03 * col_diff
    )


def _compute_gae(traj: List[Transition], gamma: float, lam: float) -> None:
    gae = 0.0
    next_val = 0.0
    for i in range(len(traj) - 1, -1, -1):
        tr = traj[i]
        delta = tr.reward + gamma * next_val - tr.v_critic
        gae = delta + gamma * lam * gae
        tr.adv = gae
        tr.ret = gae + tr.v_critic
        next_val = tr.v_critic


def _set_critic_warmup(model: Policy, warmup: bool) -> None:
    """Keep the cloned policy fixed while fitting new values, including its shared state encoder."""
    model.requires_grad_(not warmup)
    if warmup:
        if isinstance(model, JadeMonsoonStudent):
            heads = (model.val_fc1, model.val_fc2)
        else:
            heads = (model.v_obs_head, model.v_critic_head, model.critic_priv_enc)
        for head in heads:
            head.requires_grad_(True)


@torch.no_grad()
def _batch_policy_step(
    model: Policy,
    obs_list: List[StepObs],
    device: torch.device,
    temperature: float = 1.0,
) -> Tuple[List[int], List[float], List[float]]:
    bsz = len(obs_list)
    max_a = max(o.n_actions for o in obs_list)
    grids = torch.from_numpy(np.stack([o.grid for o in obs_list])).to(device)
    gvecs = torch.from_numpy(np.stack([o.global_vec for o in obs_list])).to(device)
    cvecs = torch.from_numpy(np.stack([o.critic_vec for o in obs_list])).to(device)

    af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
    ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
    am = np.zeros((bsz, max_a), dtype=np.bool_)
    for i, o in enumerate(obs_list):
        na = o.n_actions
        af[i, :na] = o.action_feats
        ac[i, :na] = o.action_coords
        am[i, :na] = True

    out = model(
        grids,
        gvecs,
        torch.from_numpy(af).to(device),
        torch.from_numpy(ac).to(device),
        torch.from_numpy(am).to(device),
        critic_vec=cvecs,
    )
    logits = order_logits(out["logits"].float(), smoke_options(obs_list, max_a, device))
    if temperature != 1.0:
        logits = logits / max(1e-4, temperature)
    dist = Categorical(logits=logits)
    actions = dist.sample()
    logps = dist.log_prob(actions)
    return (
        [int(a) for a in actions.cpu().tolist()],
        [float(lp) for lp in logps.cpu().tolist()],
        [float(v) for v in out.get("v_critic", out["v_obs"]).float().cpu().tolist()],
    )


def _collate_transitions(batch: List[Transition], device: torch.device) -> Dict[str, torch.Tensor]:
    bsz = len(batch)
    max_a = max(t.action_feats.shape[0] for t in batch)
    grids = torch.from_numpy(np.stack([t.grid for t in batch])).float().to(device, non_blocking=True)
    gvecs = torch.from_numpy(np.stack([t.global_vec for t in batch])).to(device, non_blocking=True)
    cvecs = torch.from_numpy(np.stack([t.critic_vec for t in batch])).to(device, non_blocking=True)

    af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
    ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
    am = np.zeros((bsz, max_a), dtype=np.bool_)
    for i, t in enumerate(batch):
        na = t.action_feats.shape[0]
        af[i, :na] = t.action_feats.astype(np.float32)
        ac[i, :na] = t.action_coords.astype(np.int64)
        am[i, :na] = True

    return {
        "grid": grids,
        "global_vec": gvecs,
        "critic_vec": cvecs,
        "action_feats": torch.from_numpy(af).to(device, non_blocking=True),
        "action_coords": torch.from_numpy(ac).to(device, non_blocking=True),
        "action_mask": torch.from_numpy(am).to(device, non_blocking=True),
        "smoke_options": smoke_options(batch, max_a, device),
        "action": torch.tensor([t.action for t in batch], dtype=torch.long, device=device),
        "old_logp": torch.tensor([t.logp for t in batch], dtype=torch.float32, device=device),
        "adv": torch.tensor([t.adv for t in batch], dtype=torch.float32, device=device),
        "ret": torch.tensor([t.ret for t in batch], dtype=torch.float32, device=device),
    }


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--init-ckpt", type=str, required=True, help="Starting .pt checkpoint or exported .jmnet student")
    p.add_argument("--order-priors", nargs=4, type=float, metavar=("THRIFT", "GROVES", "TEMPO", "HQ"),
                   help="Initialize extra trainable action channels on a student or teacher before PPO")
    p.add_argument("--defense-prior", type=float, default=0.0, help="Reinforce threatened HQs with --order-priors")
    p.add_argument("--range-priors", type=float, nargs=8,
                   help="Student weights for HQ reach, advance, safe shots, guard coverage, shots, home, threats and standoff")
    p.add_argument("--keep-evals", action="store_true", help="Keep each evaluated checkpoint for larger tournaments")
    p.add_argument("--bc-ref-ckpt", type=str, default="", help="Optional separate KL anchor checkpoint (defaults to --init-ckpt)")
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--out-dir", type=str, default="checkpoints")
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--updates", type=int, default=40)
    p.add_argument("--steps-per-update", type=int, default=8192)
    p.add_argument("--ppo-epochs", type=int, default=3)
    p.add_argument("--minibatch", type=int, default=128)
    p.add_argument("--lr", type=float, default=1.2e-4)
    p.add_argument("--gamma", type=float, default=0.995)
    p.add_argument("--gae-lambda", type=float, default=0.95)
    p.add_argument("--clip-eps", type=float, default=0.2)
    p.add_argument("--ent-coef", type=float, default=0.012)
    p.add_argument("--kl-coef", type=float, default=0.025, help="Gentle KL anchor to BC warm-start")
    p.add_argument("--preset", type=str, default="blitz", choices=["blitz", "standard", "campaign", "mixed", "all"])
    p.add_argument("--eval-every", type=int, default=5)
    p.add_argument("--eval-pairs", type=int, default=16)
    p.add_argument("--eval-mode", type=str, default="both", choices=["blitz", "standard", "campaign", "both", "all"])
    p.add_argument("--critic-warmup", type=int, default=2, help="Initial updates training only value heads")
    p.add_argument("--rollout-temp", type=float, default=1.0, help="Sampling temperature during PPO rollouts")
    p.add_argument("--selfplay-frac", type=float, default=0.45, help="Fraction of pure self-play matches")
    p.add_argument("--league-frac", type=float, default=0.25, help="Fraction of historical neural league matches")
    p.add_argument("--solo-frac", type=float, default=0.0,
                   help="Fraction against the project's embedded Strategist, Warden and Blitz")
    p.add_argument("--league-rival", help="Play this frozen .pt or .jmnet on alternate league updates")
    p.add_argument("--seed", type=int, default=2026)
    p.add_argument("--device", default="auto", help="auto, cpu, mps, or a CUDA device")
    args = p.parse_args()
    if min(args.workers, args.updates, args.steps_per_update, args.ppo_epochs, args.minibatch, args.eval_every, args.eval_pairs) < 1:
        p.error("Worker, update, step, epoch, minibatch and evaluation counts must be positive")
    fractions = (args.selfplay_frac, args.league_frac, args.solo_frac)
    if not all(0 <= f <= 1 for f in fractions) or math.fsum(fractions) > 1:
        p.error("Self-play, league and Solo fractions must each be nonnegative and sum to at most one")
    if args.league_rival and args.league_frac == 0:
        p.error("--league-rival requires a positive --league-frac")
    if not math.isfinite(args.rollout_temp) or args.rollout_temp <= 0:
        p.error("--rollout-temp must be finite and positive")

    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)
    os.makedirs(args.out_dir, exist_ok=True)

    device = select_device(args.device)
    use_amp = device.type == "cuda"
    amp_dtype = torch.bfloat16 if (use_amp and torch.cuda.is_bf16_supported()) else torch.float16

    model, init_ckpt = load_policy_checkpoint(args.init_ckpt, device)
    student = isinstance(model, JadeMonsoonStudent)
    if args.defense_prior and (not args.order_priors or not math.isfinite(args.defense_prior)):
        p.error("--defense-prior needs --order-priors and a finite weight")
    if args.order_priors:
        if not all(map(math.isfinite, args.order_priors)):
            p.error("--order-priors requires four finite weights")
        model = with_order_priors(model, *args.order_priors, defense=args.defense_prior)
    if args.range_priors:
        if not student or model.range_weights is not None or not all(map(math.isfinite, args.range_priors)):
            p.error("--range-priors requires eight finite weights and a student without range features")
        model = with_range_priors(model, args.range_priors)
    architecture = {"hidden_dim": model.hidden_dim} if student else {"config": dict(init_ckpt["config"])}
    if not student and model.order_head is not None:
        architecture["config"]["order_channels"] = model.order_head[0].out_features

    def save_policy(update: int, scores: dict, best: bool) -> None:
        kind = "student" if student else "ppo"
        tag = "best" if best else "latest"
        checkpoint = {
            "protocol_version": PROTOCOL_VERSION, "model_state": model.state_dict(),
            **architecture, "update": update, "eval": scores, "order_priors": args.order_priors,
            "defense_prior": args.defense_prior, "range_priors": args.range_priors,
        }
        torch.save(checkpoint, os.path.join(args.out_dir, f"{kind}_{tag}.pt"))
        if args.keep_evals and (not best or update == 0):
            torch.save(checkpoint, os.path.join(args.out_dir, f"{kind}_{update:03d}.pt"))
        if student and best:
            export_jmnet(model, os.path.join(args.out_dir, "neural_student.jmnet"))

    if args.bc_ref_ckpt:
        bc_ref, _ = load_policy_checkpoint(args.bc_ref_ckpt, device)
        if type(bc_ref) is not type(model) or model.state_dict().keys() != bc_ref.state_dict().keys() or any(
            a.shape != b.shape for a, b in zip(model.parameters(), bc_ref.parameters())
        ):
            p.error("The league reference must use the same architecture as the starting model")
    else:
        bc_ref = copy.deepcopy(model)
    bc_ref.eval()
    bc_ref.requires_grad_(False)

    league_pool: List[dict] = [copy.deepcopy(bc_ref.state_dict())]
    if args.bc_ref_ckpt:
        league_pool.append(copy.deepcopy(model.state_dict()))
    opp_model = copy.deepcopy(model).eval()
    rival = load_policy(args.league_rival, device) if args.league_rival else None

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    scaler = torch.amp.GradScaler("cuda", enabled=(use_amp and amp_dtype == torch.float16))

    print(f"[PPO] Starting {type(model).__name__} PPO on {device} | params={count_parameters(model):,} | workers={args.workers}")
    env = ParallelGodotEnv(args.workers, args.godot, args.project)
    n_decks = env.num_decks

    def run_eval_suite(seed_base: int) -> Tuple[float, Dict[str, dict], str]:
        maps = {
            "both": ("blitz", "standard"),
            "all": ("blitz", "standard", "campaign"),
        }.get(args.eval_mode, (args.eval_mode,))
        pairs = args.eval_pairs if len(maps) == 1 else max(6, args.eval_pairs // len(maps))
        results = {}
        parts = []
        wins = games = 0
        policy = _evaluation_policy(model, device)
        for index, preset in enumerate(maps):
            ev = eval_vs_skirmish(policy, env, device, num_pairs=pairs, preset=preset, base_seed=seed_base + index * 500)
            require_complete_eval(ev, pairs)
            results[preset] = ev
            wins += ev["wins"]
            games += ev["games"]
            parts.append(f"{preset} {ev['wins']}/{ev['games']} ({ev['win_rate']:.1f}%)")
        if len(maps) == 1:
            return ev["win_rate"], ev, parts[0]
        rate = 100.0 * wins / games
        results["combined_wr"] = rate
        return rate, results, f"COMBINED {wins}/{games} ({rate:.1f}%) | " + " | ".join(parts)

    try:
        # Baseline eval before PPO begins (exact same mirrored seed suite 91000 as periodic evals for apples-to-apples comparison!)
        best_wr, base_eval, base_msg = run_eval_suite(91000)
        print(f"[PPO] Baseline Eval: {base_msg}", flush=True)
        save_policy(0, base_eval, best=True)

        # Keep the initial checkpoint intact if no update improves on it.
        # Only reset demonstration values on the learner about to be refitted.
        if args.critic_warmup > 0:
            layers = (model.val_fc2,) if student else (model.v_obs_head[-1], model.v_critic_head[-1])
            for layer in layers:
                torch.nn.init.orthogonal_(layer.weight, gain=0.05)
                torch.nn.init.zeros_(layer.bias)

        # Each match finishes under the policies that started it.
        seed_counter = args.seed * 100
        worker_mode: List[str] = ["self"] * args.workers
        solo_counts = Counter()
        worker_bufs: List[Dict[int, List[Transition]]] = [{0: [], 1: []} for _ in range(args.workers)]
        worker_prev_pot: List[Dict[int, Optional[float]]] = [{0: None, 1: None} for _ in range(args.workers)]

        def assign_match(w: int) -> Tuple[int, str, int, int, int]:
            nonlocal seed_counter
            seed_counter += 1
            pr, seat = rollout_layout(args.preset, seed_counter)
            d0 = random.randrange(n_decks)
            d1 = random.randrange(n_decks)
            r = random.random()
            if r < args.selfplay_frac:
                worker_mode[w] = "self"
                opp = 0
            elif r < args.selfplay_frac + args.league_frac:
                worker_mode[w] = f"league_p{seat}"
                opp = 0
            elif r < sum(fractions):
                worker_mode[w], opp = _solo_match(solo_counts, pr, seat)
            else:
                worker_mode[w] = f"skirmish_p{seat}"
                opp = seat + 1
            worker_bufs[w] = {0: [], 1: []}
            worker_prev_pot[w] = {0: None, 1: None}
            return (seed_counter, pr, d0, d1, opp)

        for upd in range(1, args.updates + 1):
            t_roll = time.time()
            # A rival can have a different architecture. Play it greedily as
            # deployed, with no access to the training critic's private inputs.
            against_rival = rival is not None and upd % 2 == 0
            if not against_rival:
                opp_model.load_state_dict(random.choice(league_pool))
            model.eval()

            completed_trajs: List[Transition] = []
            ep_wins_skirmish = 0
            ep_games_skirmish = 0
            solo_games = Counter()
            solo_wins = Counter()
            ep_games_total = 0

            init_specs = [(*assign_match(w), True) for w in range(args.workers)]
            worker_obs: List[Optional[StepObs]] = list(env.reset_many(init_specs))
            while any(o is not None for o in worker_obs):
                learner_w: List[int] = []
                learner_o: List[StepObs] = []
                opp_w: List[int] = []
                opp_o: List[StepObs] = []

                for w in range(args.workers):
                    o = worker_obs[w]
                    if o is None:
                        continue
                    if o.done:
                        raise RuntimeError(f"Worker {w} finished before its first PPO decision")
                    m = worker_mode[w]
                    is_opp_turn = (m == "league_p0" and o.player_idx == 1) or (m == "league_p1" and o.player_idx == 0)
                    if is_opp_turn:
                        opp_w.append(w)
                        opp_o.append(o)
                    else:
                        learner_w.append(w)
                        learner_o.append(o)

                step_indices: List[int] = []
                step_actions: List[int] = []

                if learner_w:
                    acts, logps, vcs = _batch_policy_step(model, learner_o, device, temperature=args.rollout_temp)
                    for w, o, a, lp, vc in zip(learner_w, learner_o, acts, logps, vcs):
                        seat = o.player_idx
                        pot = _potential(o, seat)
                        prev_p = worker_prev_pot[w][seat]
                        if prev_p is not None and worker_bufs[w][seat]:
                            worker_bufs[w][seat][-1].reward += float(np.clip(pot - prev_p, -0.15, 0.15))
                        worker_prev_pot[w][seat] = pot
                        worker_bufs[w][seat].append(
                            Transition(
                                grid=o.grid.astype(np.float16),
                                global_vec=o.global_vec,
                                critic_vec=o.critic_vec,
                                action_feats=o.action_feats.astype(np.float16),
                                action_coords=o.action_coords.astype(np.int16),
                                action=a,
                                logp=lp,
                                v_critic=vc,
                                smoke_options=getattr(o, "smoke_options", None),
                            )
                        )
                        step_indices.append(w)
                        step_actions.append(a)

                if opp_w:
                    if against_rival:
                        o_acts, _ = batch_infer_actions(rival, opp_o, device)
                    else:
                        o_acts, _ = batch_infer_actions(opp_model, opp_o, device, temperature=min(0.8, args.rollout_temp))
                    for w, a in zip(opp_w, o_acts):
                        step_indices.append(w)
                        step_actions.append(a)

                if not step_indices:
                    raise RuntimeError("No action for an active PPO worker")

                next_obs_list = env.step_many(step_indices, step_actions, include_critic=True)
                to_reset: List[Tuple[int, Tuple[int, str, int, int, int]]] = []

                for w, nxt in zip(step_indices, next_obs_list):
                    if nxt.done:
                        if nxt.winner < 0:
                            raise RuntimeError(f"Worker {w} stalled during PPO")
                        ep_games_total += 1
                        m = worker_mode[w]
                        if m in ("skirmish_p0", "skirmish_p1"):
                            ep_games_skirmish += 1
                            ep_wins_skirmish += int(m == f"skirmish_p{nxt.winner}")
                        elif (style := m.partition("_")[0]) in SOLO_RIVALS:
                            solo_games[style] += 1
                            solo_wins[style] += int(m == f"{style}_p{nxt.winner}")

                        for seat in (0, 1):
                            buf = worker_bufs[w][seat]
                            if not buf:
                                continue
                            term_r = 1.0 if nxt.winner == seat else -1.0
                            buf[-1].reward += term_r
                            _compute_gae(buf, args.gamma, args.gae_lambda)
                            completed_trajs.extend(buf)
                        worker_obs[w] = None
                    else:
                        worker_obs[w] = nxt

                # Drain in-flight games before changing policies. Carrying partial
                # trajectories over an update mixes likelihoods and critic values.
                if len(completed_trajs) < args.steps_per_update:
                    to_reset = [(w, assign_match(w)) for w, obs in enumerate(worker_obs) if obs is None]
                if to_reset:
                    rfuts = [
                        (w, env.pool.submit(env.workers[w].reset, *spec, True))
                        for w, spec in to_reset
                    ]
                    for w, fut in rfuts:
                        worker_obs[w] = fut.result()

            roll_s = time.time() - t_roll

            # Normalize advantages across the rollout batch
            advs = np.array([t.adv for t in completed_trajs], dtype=np.float32)
            adv_mean = float(advs.mean())
            adv_std = float(advs.std()) + 1e-8
            for t in completed_trajs:
                t.adv = (t.adv - adv_mean) / adv_std

            # PPO Optimization Epochs
            t_opt = time.time()
            _set_critic_warmup(model, upd <= args.critic_warmup)
            model.train()
            prog = float(upd - 1) / max(1.0, float(args.updates))
            cur_lr = args.lr * (0.15 + 0.85 * 0.5 * (1.0 + math.cos(math.pi * prog)))
            cur_kl_coef = args.kl_coef * (0.2 + 0.8 * (1.0 - prog))
            for pg in opt.param_groups:
                pg["lr"] = cur_lr

            pi_loss_sum = 0.0
            v_loss_sum = 0.0
            ent_sum = 0.0
            kl_sum = 0.0
            n_mb = 0

            lens = np.array([t.action_feats.shape[0] for t in completed_trajs], dtype=np.float32)
            for _ep in range(args.ppo_epochs):
                for mb_idx in _minibatches(lens, args.minibatch):
                    batch = _collate_transitions([completed_trajs[int(i)] for i in mb_idx], device)

                    opt.zero_grad(set_to_none=True)
                    with torch.amp.autocast("cuda", enabled=use_amp, dtype=amp_dtype):
                        out = model(
                            batch["grid"],
                            batch["global_vec"],
                            batch["action_feats"],
                            batch["action_coords"],
                            batch["action_mask"],
                            critic_vec=batch["critic_vec"],
                        )
                        logits = order_logits(out["logits"].float(), batch["smoke_options"])
                        scaled_logits = logits / max(1e-4, args.rollout_temp) if args.rollout_temp != 1.0 else logits
                        dist = Categorical(logits=scaled_logits)
                        new_logp = dist.log_prob(batch["action"])
                        entropy = dist.entropy().mean()

                        ratio = (new_logp - batch["old_logp"]).exp()
                        surr1 = ratio * batch["adv"]
                        surr2 = torch.clamp(ratio, 1.0 - args.clip_eps, 1.0 + args.clip_eps) * batch["adv"]
                        pi_loss = -torch.min(surr1, surr2).mean()

                        v_loss = F.mse_loss(out["v_obs"].float(), batch["ret"])
                        if "v_critic" in out:
                            v_loss = 0.5 * (v_loss + F.mse_loss(out["v_critic"].float(), batch["ret"]))

                        # Gentle KL to BC reference on valid actions
                        with torch.no_grad():
                            ref_out = bc_ref(
                                batch["grid"],
                                batch["global_vec"],
                                batch["action_feats"],
                                batch["action_coords"],
                                batch["action_mask"],
                                critic_vec=None,
                            )
                            ref_logits = order_logits(ref_out["logits"].float(), batch["smoke_options"])
                            ref_logp_all = F.log_softmax(ref_logits, dim=-1)
                        cur_logp_all = F.log_softmax(logits, dim=-1)
                        cur_p_all = cur_logp_all.exp()
                        am = batch["action_mask"]
                        safe_kl = torch.where(am, cur_p_all * (cur_logp_all - ref_logp_all), torch.zeros_like(logits))
                        kl_bc = safe_kl.sum(dim=-1).mean()

                        if upd <= args.critic_warmup:
                            loss = v_loss
                        else:
                            loss = pi_loss + 0.5 * v_loss - args.ent_coef * entropy + cur_kl_coef * kl_bc

                    scaler.scale(loss).backward()
                    scaler.unscale_(opt)
                    torch.nn.utils.clip_grad_norm_(model.parameters(), 0.5)
                    scaler.step(opt)
                    scaler.update()

                    pi_loss_sum += float(pi_loss.item())
                    v_loss_sum += float(v_loss.item())
                    ent_sum += float(entropy.item())
                    kl_sum += float(kl_bc.item())
                    n_mb += 1

            opt_s = time.time() - t_opt
            sk_str = (
                f"{ep_wins_skirmish}/{ep_games_skirmish} ({100.0*ep_wins_skirmish/ep_games_skirmish:.0f}%)"
                if ep_games_skirmish > 0
                else "n/a"
            )
            print(
                f"  Upd {upd:03d}/{args.updates:03d} | steps={len(completed_trajs):5d} ({ep_games_total:2d}g, roll={roll_s:4.1f}s, opt={opt_s:3.1f}s) | "
                f"pi={pi_loss_sum/max(1,n_mb):+.3f} v={v_loss_sum/max(1,n_mb):.3f} ent={ent_sum/max(1,n_mb):.2f} kl={kl_sum/max(1,n_mb):.3f} | "
                f"train_vs_skirmish={sk_str}" + "".join(
                    f" {s}={solo_wins[s]}/{solo_games[s]}" for s in SOLO_RIVALS if solo_games[s]
                ),
                flush=True,
            )

            # Add checkpoint snapshot to league pool every 4 updates (keep max 8 diverse checkpoints)
            if upd % 4 == 0:
                league_pool.append(copy.deepcopy(model.state_dict()))
                if len(league_pool) > 8:
                    league_pool.pop(1)  # Always retain BC anchor at index 0

            # Periodic mirrored evaluation vs SkirmishAI!
            if upd % args.eval_every == 0 or upd == args.updates:
                ev_wr, ev_data, ev_msg = run_eval_suite(91000)
                tag = ""
                if ev_wr > best_wr:
                    best_wr = ev_wr
                    save_policy(upd, ev_data, best=True)
                    tag = "  <-- NEW BEST!"
                save_policy(upd, ev_data, best=False)
                print(f"  [EVAL upd={upd:03d}] {ev_msg}{tag}", flush=True)

    finally:
        env.close()


if __name__ == "__main__":
    main()
