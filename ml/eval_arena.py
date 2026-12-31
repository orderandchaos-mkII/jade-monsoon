"""Mirrored-seat Evaluation Arena: tests a trained checkpoint against SkirmishAI (or another checkpoint)."""

from __future__ import annotations

import argparse
from collections import deque
from itertools import combinations
import json
import math
from pathlib import Path
import time
from typing import Dict, Iterator, List, Optional, Tuple

import numpy as np
import torch
from torch.distributions import Categorical

from model import JadeMonsoonStudent, JadeMonsoonTeacher, select_device
from protocol import ACTION_DIM, COORD_DIM, PROTOCOL_VERSION, SOLO_RIVALS, ParallelGodotEnv, StepObs, solo_mode
from student_weights import load_student

Policy = JadeMonsoonTeacher | JadeMonsoonStudent


def smoke_options(rows, width: int, device: torch.device) -> torch.Tensor:
    """Batch the worker's visible-shot checks separately from the legal action set."""
    result = np.zeros((len(rows), width), dtype=np.uint8)
    for i, row in enumerate(rows):
        options = getattr(row, "smoke_options", None)
        if options is not None:
            result[i, :len(options)] = options
    return torch.from_numpy(result).to(device)


def order_logits(logits: torch.Tensor, options: torch.Tensor, *, greedy: bool = False) -> torch.Tensor:
    """Preserve the network's full action context, then apply the artillery check."""
    blocked = options == 2
    if greedy:
        # Match DistilledNeuralAI._select_order. If the top shell would spend a
        # shot, prefer the best non-battery order, including smoke cards.
        blocked = blocked.gather(1, logits.argmax(1, keepdim=True)) & (options != 0)
    # For exploration the support must stay fixed across PPO epochs. Each
    # battery without a visible target can still be sampled independently.
    return logits.masked_fill(blocked, -1e9)


def format_record(wins: int, games: int) -> str:
    return f"{wins:2d}/{games:2d} ({100 * wins / games:5.1f}%)" if games else "   no games   "


def require_complete_eval(result: dict, num_pairs: int) -> None:
    if result["stuck"] or result["games"] != 2 * num_pairs:
        raise RuntimeError(
            f"Incomplete evaluation: {result['games']}/{2 * num_pairs} games completed, {result['stuck']} stuck"
        )


def batch_infer_actions(
    model: Policy,
    obs_list: List[StepObs],
    device: torch.device,
    temperature: float = 0.0,
) -> Tuple[List[int], List[float]]:
    bsz = len(obs_list)
    max_a = max(o.n_actions for o in obs_list)
    grids = torch.from_numpy(np.stack([o.grid for o in obs_list])).to(device)
    gvecs = torch.from_numpy(np.stack([o.global_vec for o in obs_list])).to(device)

    af = np.zeros((bsz, max_a, ACTION_DIM), dtype=np.float32)
    ac = np.full((bsz, max_a, COORD_DIM), -1, dtype=np.int64)
    am = np.zeros((bsz, max_a), dtype=np.bool_)
    for i, o in enumerate(obs_list):
        na = o.n_actions
        af[i, :na] = o.action_feats
        ac[i, :na] = o.action_coords
        am[i, :na] = True

    with torch.no_grad():
        out = model(
            grids,
            gvecs,
            torch.from_numpy(af).to(device),
            torch.from_numpy(ac).to(device),
            torch.from_numpy(am).to(device),
        )
        logits = order_logits(out["logits"].float(), smoke_options(obs_list, max_a, device),
                              greedy=temperature <= 1e-5)
        v_obs = out["v_obs"].float().cpu().tolist()
        if temperature <= 1e-5:
            acts = logits.argmax(dim=-1).cpu().tolist()
        else:
            dist = Categorical(logits=logits / temperature)
            acts = dist.sample().cpu().tolist()
    return [int(a) for a in acts], [float(v) for v in v_obs]


def _pairings(num_pairs: int, n_decks: int, all_matchups: bool, round_offset: int = 0) -> Iterator[Tuple[int, int, int]]:
    """Yield seed index and the two decks. Full sweeps swap both seats and decks."""
    if all_matchups:
        if n_decks < 2 or num_pairs != n_decks * (n_decks - 1):
            raise ValueError("A full sweep needs both assignments of every distinct deck pairing")
        for i, (left, right) in enumerate(combinations(range(n_decks), 2)):
            yield i, left, right
            yield i, right, left
        return
    # In each block every deck plays once on either side of the matchup.
    # Rotate opponents across blocks until all assignments have been tested.
    for i in range(num_pairs):
        block, left = divmod(i, n_decks)
        shift = 1 + (block + round_offset) % max(1, n_decks - 1)
        yield i, left, (left + shift) % n_decks


def _play_series(
    model_a: Policy,
    model_b: Policy | str | None,
    env: ParallelGodotEnv,
    device: torch.device,
    num_pairs: int,
    n_decks: int,
    preset: str,
    temperature: float,
    base_seed: int,
    seed_pattern: Tuple[int, int] = (197, 13),
    all_matchups: bool = False,
) -> Iterator[Tuple[int, int, int, StepObs]]:
    """Yield both decks, model A's seat and the final observation for every scheduled game."""
    if isinstance(model_b, str):
        modes = (solo_mode(model_b, 0), solo_mode(model_b, 1))
        model_b = None
    else:
        modes = (1, 2) if model_b is None else (0, 0)
    jobs = deque()
    stride, offset = seed_pattern
    map_index = {"blitz": 0, "standard": 1, "campaign": 2}.get(preset, 0)
    offset_rounds = map_index * math.ceil(num_pairs / n_decks)
    for i, d0, d1 in _pairings(num_pairs, n_decks, all_matchups, offset_rounds):
        seed = base_seed + i * stride + offset
        jobs.append((seed, d0, d1, 0))
        jobs.append((seed, d1, d0, 1))

    active: Dict[int, StepObs] = {}
    seats: Dict[int, Tuple[int, int, int]] = {}
    while jobs or active:
        # A reset can finish a game before the first decision. Refill the
        # worker on the next pass even if every reset was terminal.
        pending = []
        for w in range(env.n_workers):
            if not jobs:
                break
            if w in active:
                continue
            seed, d0, d1, seat = jobs.popleft()
            seats[w] = (d0, d1, seat)
            opp = modes[seat]
            pending.append((w, env.pool.submit(env.workers[w].reset, seed, preset, d0, d1, opp, False)))
        for w, future in pending:
            obs = future.result()
            if obs.done:
                yield (*seats[w], obs)
            else:
                active[w] = obs
        if not active:
            continue

        # The worker handles SkirmishAI and Solo styles internally. Otherwise batch decisions
        # by the model responsible for the active seat in each mirrored game.
        groups = ([], [])
        for w, obs in active.items():
            seat = seats[w][2]
            group = 1 if model_b is not None and obs.player_idx != seat else 0
            groups[group].append(w)
        indices, actions = [], []
        for model, workers in zip((model_a, model_b), groups):
            if workers:
                choices, _ = batch_infer_actions(model, [active[w] for w in workers], device, temperature)
                indices.extend(workers)
                actions.extend(choices)
        for w, obs in zip(indices, env.step_many(indices, actions, include_critic=False)):
            if obs.done:
                del active[w]
                yield (*seats[w], obs)
            else:
                active[w] = obs


def eval_vs_skirmish(
    model: Policy,
    env: ParallelGodotEnv,
    device: torch.device,
    num_pairs: int = 20,
    preset: str = "blitz",
    temperature: float = 0.0,
    base_seed: int = 90000,
    deck_limit: Optional[int] = None,
    all_matchups: bool = False,
) -> Dict[str, float]:
    """Runs `num_pairs * 2` mirrored games (model plays P0 & P1 on every seed/deck pair)."""
    model.eval()
    t0 = time.time()
    n_decks = min(env.num_decks, deck_limit) if deck_limit else env.num_decks

    wins = 0
    p0_wins = 0
    p0_games = 0
    p1_wins = 0
    p1_games = 0
    total = 0
    rounds_sum = 0
    stuck = 0
    # Per-deck telemetry: deck_idx -> {ai_w, ai_g, opp_w, opp_g, all_w, all_g}
    deck_stats: Dict[int, Dict[str, int]] = {
        i: {"ai_w": 0, "ai_g": 0, "opp_w": 0, "opp_g": 0, "all_w": 0, "all_g": 0}
        for i in range(n_decks)
    }

    for d0, d1, seat, obs in _play_series(
        model, None, env, device, num_pairs, n_decks, preset, temperature, base_seed, all_matchups=all_matchups,
    ):
        ai_deck = d0 if seat == 0 else d1
        opp_deck = d1 if seat == 0 else d0
        if obs.winner < 0:
            stuck += 1
            continue
        total += 1
        rounds_sum += obs.round_num
        won = obs.winner == seat
        if won:
            wins += 1
        if seat == 0:
            p0_games += 1
            if won:
                p0_wins += 1
        else:
            p1_games += 1
            if won:
                p1_wins += 1
        deck_stats[ai_deck]["ai_g"] += 1
        deck_stats[ai_deck]["all_g"] += 1
        deck_stats[opp_deck]["opp_g"] += 1
        deck_stats[opp_deck]["all_g"] += 1
        if won:
            deck_stats[ai_deck]["ai_w"] += 1
            deck_stats[ai_deck]["all_w"] += 1
        else:
            deck_stats[opp_deck]["opp_w"] += 1
            deck_stats[opp_deck]["all_w"] += 1

    wr = wins / max(1, total)
    wr_clamped = min(0.995, max(0.005, wr))
    elo_diff = 400.0 * math.log10(wr_clamped / (1.0 - wr_clamped))
    return {
        "wins": wins,
        "games": total,
        "stuck": stuck,
        "win_rate": 100.0 * wr,
        "p0_win_rate": 100.0 * p0_wins / max(1, p0_games),
        "p1_win_rate": 100.0 * p1_wins / max(1, p1_games),
        "elo_vs_skirmish": elo_diff,
        "avg_rounds": rounds_sum / max(1, total),
        "elapsed_s": time.time() - t0,
        "deck_stats": deck_stats,
    }


def eval_model_vs_model(
    model_a: Policy,
    model_b: Policy | str,
    env: ParallelGodotEnv,
    device: torch.device,
    num_pairs: int = 14,
    preset: str = "blitz",
    temperature: float = 0.0,
    base_seed: int = 95000,
    seed_pattern: Optional[Tuple[int, int]] = None,
    all_matchups: bool = False,
) -> Dict[str, float]:
    """Play both seats against a second policy or a named embedded Solo opponent."""
    model_a.eval()
    if not isinstance(model_b, str):
        model_b.eval()
    if seed_pattern is None:
        # A fixed base seed gives exactly the same deals against all native opponents.
        seed_pattern = (197, 13) if isinstance(model_b, str) else (211, 7)
    t0 = time.time()
    n_decks = env.num_decks

    a_wins = 0
    total = 0
    rounds_sum = 0
    stuck = 0

    for _, _, seat, obs in _play_series(
        model_a, model_b, env, device, num_pairs, n_decks, preset, temperature, base_seed, seed_pattern, all_matchups,
    ):
        if obs.winner < 0:
            stuck += 1
            continue
        total += 1
        rounds_sum += obs.round_num
        if obs.winner == seat:
            a_wins += 1

    wr = a_wins / max(1, total)
    wr_c = min(0.995, max(0.005, wr))
    elo = 400.0 * math.log10(wr_c / (1.0 - wr_c))
    return {
        "wins": a_wins,
        "games": total,
        "stuck": stuck,
        "win_rate": 100.0 * wr,
        "elo_diff": elo,
        "avg_rounds": rounds_sum / max(1, total),
        "elapsed_s": time.time() - t0,
    }


def load_policy_checkpoint(ckpt_path: str, device: torch.device) -> Tuple[Policy, dict]:
    if Path(ckpt_path).suffix == ".jmnet":
        # A checkout includes the quantized student, but not the local optimizer snapshots.
        student = load_student(Path(ckpt_path)).to(device)
        return student, {"protocol_version": PROTOCOL_VERSION, "hidden_dim": student.hidden_dim,
                         "model_state": student.state_dict()}
    ckpt = torch.load(ckpt_path, map_location=device, weights_only=True)
    if ckpt.get("protocol_version") != PROTOCOL_VERSION:
        raise ValueError(f"{ckpt_path} is incompatible with observation version {PROTOCOL_VERSION}. Retrain on current data.")
    if "hidden_dim" in ckpt:
        model = JadeMonsoonStudent(hidden_dim=ckpt["hidden_dim"], use_ranges="range_weights" in ckpt["model_state"],
                                   use_responses="response_weights" in ckpt["model_state"]).to(device)
    else:
        model = JadeMonsoonTeacher(**ckpt["config"]).to(device)
    model.load_state_dict(ckpt["model_state"])
    model.eval()
    return model, ckpt


def load_teacher_checkpoint(ckpt_path: str, device: torch.device) -> Tuple[JadeMonsoonTeacher, dict]:
    model, ckpt = load_policy_checkpoint(ckpt_path, device)
    if not isinstance(model, JadeMonsoonTeacher):
        raise ValueError(f"Expected a teacher checkpoint at {ckpt_path}")
    return model, ckpt


def load_policy(path: str, device: torch.device) -> Policy:
    return load_policy_checkpoint(path, device)[0]


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--ckpt", type=str, required=True, help="Teacher or student checkpoint, or exported .jmnet")
    rival = p.add_mutually_exclusive_group()
    rival.add_argument("--opp-ckpt", type=str, default="", help="Optional opponent checkpoint for ML vs ML gauntlet")
    rival.add_argument("--solo-opponent", choices=SOLO_RIVALS, help="Play against this project's embedded Solo AI")
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--workers", type=int, default=4)
    schedule = p.add_mutually_exclusive_group()
    schedule.add_argument("--pairs", type=int, default=20, help="Mirrored pairs (total games = 2 * pairs)")
    schedule.add_argument("--all-matchups", action="store_true", help="Four games per deck pairing, swapping decks and seats")
    p.add_argument("--base-seed", type=int, help="Use fresh map seeds for a held-out evaluation")
    p.add_argument("--preset", type=str, default="blitz", choices=["blitz", "standard", "campaign"])
    p.add_argument("--temp", type=float, default=0.0)
    p.add_argument("--device", default="auto", help="auto, cpu, mps, or a CUDA device")
    args = p.parse_args()
    if args.pairs < 1:
        p.error("--pairs must be positive")

    device = select_device(args.device)
    model = load_policy(args.ckpt, device)
    opponent = load_policy(args.opp_ckpt, device) if args.opp_ckpt else args.solo_opponent
    root = Path(args.project)
    starters = json.loads((root / "data/starter_decks.json").read_text(encoding="utf-8"))
    roster = json.loads((root / "tools/simulation_roster.json").read_text(encoding="utf-8"))
    deck_names = [deck["name"] for deck in starters["starter_decks"] + roster["decks"]]
    print(f"Using roster v{roster['version']} with {len(deck_names)} decks")
    env = ParallelGodotEnv(args.workers, args.godot, args.project)
    try:
        if args.all_matchups:
            args.pairs = env.num_decks * (env.num_decks - 1)
        options = dict(num_pairs=args.pairs, preset=args.preset, temperature=args.temp, all_matchups=args.all_matchups)
        if args.base_seed is not None:
            options["base_seed"] = args.base_seed
        if opponent is not None:
            res = eval_model_vs_model(model, opponent, env, device, **options)
            require_complete_eval(res, args.pairs)
            print(
                f"[H2H {args.preset}] {res['wins']}/{res['games']} ({res['win_rate']:.1f}%) | "
                f"Elo={res['elo_diff']:+.0f} vs {args.opp_ckpt or args.solo_opponent} | "
                f"avg_rounds={res['avg_rounds']:.1f} | {res['elapsed_s']:.1f}s"
            )
            return
        res = eval_vs_skirmish(model, env, device, **options)
        require_complete_eval(res, args.pairs)
        print(
            f"[EVAL {args.preset}] {res['wins']}/{res['games']} ({res['win_rate']:.1f}%) | "
            f"P0={res['p0_win_rate']:.1f}% P1={res['p1_win_rate']:.1f}% | "
            f"Elo={res['elo_vs_skirmish']:+.0f} vs SkirmishAI | "
            f"avg_rounds={res['avg_rounds']:.1f} | {res['elapsed_s']:.1f}s"
        )
        ds = res["deck_stats"]
        rows = []
        for idx, s in ds.items():
            if s["all_g"] == 0:
                continue
            name = deck_names[idx]
            rows.append((s["all_w"] / s["all_g"], s["ai_w"] / max(1, s["ai_g"]), name, s))
        rows.sort(key=lambda r: (-r[0], -r[1]))
        print("\n  DECK BREAKDOWN (Overall Win% | Neural AI piloting | SkirmishAI piloting):")
        for _, _, name, s in rows:
            print(
                f"    {name:<32s} | ALL {format_record(s['all_w'], s['all_g'])} | "
                f"Neural {format_record(s['ai_w'], s['ai_g'])} | "
                f"Skirmish {format_record(s['opp_w'], s['opp_g'])}"
            )
    finally:
        env.close()


if __name__ == "__main__":
    main()
