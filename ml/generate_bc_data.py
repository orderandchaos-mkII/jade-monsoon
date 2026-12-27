"""Spawns N parallel headless Godot workers to generate .jmbin BC + Value training shards."""

from __future__ import annotations

import argparse
import os
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor


def shard_ranges(total_games: int, workers: int) -> list[tuple[int, int]]:
    """Return each shard's first global game index and game count."""
    if min(total_games, workers) < 1:
        raise ValueError("Game and worker counts must be positive")
    workers = min(workers, total_games)
    base, extra = divmod(total_games, workers)
    shards = []
    offset = 0
    for i in range(workers):
        games = base + (i < extra)
        shards.append((offset, games))
        offset += games
    return shards


def _run_shard(
    shard_id: int,
    godot_bin: str,
    project_dir: str,
    games: int,
    preset: str,
    decks: str,
    out_dir: str,
    seed: int,
    eps: float,
    game_offset: int,
) -> str:
    final_path = os.path.join(out_dir, f"shard_{shard_id:02d}.jmbin")
    # A failed run should leave the last complete shard untouched.
    with tempfile.NamedTemporaryFile(dir=out_dir, suffix=".part", delete=False) as temp:
        out_path = temp.name
    cmd = [
        godot_bin,
        "--headless",
        "--path",
        project_dir,
        "--script",
        "res://tools/ml_worker.gd",
        "--",
        "--mode=dump_bc",
        f"--games={games}",
        f"--game-offset={game_offset}",
        f"--preset={preset}",
        f"--decks={decks}",
        f"--out={out_path}",
        f"--seed={seed}",
        f"--eps={eps}",
    ]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True)
        marker = next((line for line in res.stdout.splitlines() if line.startswith("DUMP COMPLETE:")), "")
        if res.returncode or not marker or "SCRIPT ERROR:" in res.stderr or "SCRIPT ERROR:" in res.stdout:
            raise RuntimeError(f"Shard {shard_id} failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")
        os.replace(out_path, final_path)
        print(f"  [shard {shard_id:02d}] {marker.replace(out_path, final_path)}", flush=True)
        return final_path
    finally:
        if os.path.exists(out_path):
            os.unlink(out_path)


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--out-dir", type=str, default=os.path.join(os.path.dirname(__file__), "data", "bc_shards"))
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--total-games", type=int, default=800)
    p.add_argument("--preset", type=str, default="all", choices=["blitz", "standard", "campaign", "mixed", "all"])
    p.add_argument("--decks", type=str, default="all", choices=["starter", "all"])
    p.add_argument("--eps", type=float, default=0.05)
    p.add_argument("--seed", type=int, default=20000)
    args = p.parse_args()

    if min(args.workers, args.total_games) < 1:
        p.error("--workers and --total-games must be positive")
    if not 0 <= args.eps <= 1:
        p.error("--eps must be between 0 and 1")
    os.makedirs(args.out_dir, exist_ok=True)
    shards = shard_ranges(args.total_games, args.workers)
    t0 = time.time()
    print(
        f"[GEN] Generating {args.total_games} {args.preset} games across {len(shards)} parallel Godot workers -> {args.out_dir}",
        flush=True,
    )
    with ThreadPoolExecutor(max_workers=len(shards)) as pool:
        futs = []
        for i, (game_offset, games) in enumerate(shards):
            futs.append(
                pool.submit(
                    _run_shard,
                    i,
                    args.godot,
                    os.path.abspath(args.project),
                    games,
                    args.preset,
                    args.decks,
                    os.path.abspath(args.out_dir),
                    args.seed + i * 100000,
                    args.eps,
                    game_offset,
                )
            )
        paths = [f.result() for f in futs]

    total_mb = sum(os.path.getsize(x) for x in paths) / (1024 * 1024)
    print(f"[GEN] Finished {len(paths)} shards ({total_mb:.1f} MB total) in {time.time() - t0:.1f}s!", flush=True)


if __name__ == "__main__":
    main()
