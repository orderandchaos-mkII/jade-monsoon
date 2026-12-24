"""Spawns N parallel headless Godot workers to generate .jmbin BC + Value training shards."""

from __future__ import annotations

import argparse
import os
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor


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
) -> str:
    out_path = os.path.join(out_dir, f"shard_{shard_id:02d}.jmbin")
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
        f"--preset={preset}",
        f"--decks={decks}",
        f"--out={out_path}",
        f"--seed={seed}",
        f"--eps={eps}",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Shard {shard_id} failed (rc={res.returncode}):\n{res.stdout}\n{res.stderr}")
    for line in res.stdout.splitlines():
        if "DUMP COMPLETE:" in line:
            print(f"  [shard {shard_id:02d}] {line}", flush=True)
    return out_path


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", type=str, required=True)
    p.add_argument("--project", type=str, default=".")
    p.add_argument("--out-dir", type=str, default="data/bc_shards")
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--total-games", type=int, default=800)
    p.add_argument("--preset", type=str, default="mixed", choices=["blitz", "standard", "mixed"])
    p.add_argument("--decks", type=str, default="all", choices=["starter", "all"])
    p.add_argument("--eps", type=float, default=0.05)
    p.add_argument("--seed", type=int, default=20000)
    args = p.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    per_worker = max(1, args.total_games // args.workers)
    rem = args.total_games - per_worker * args.workers
    t0 = time.time()
    print(
        f"[GEN] Generating {args.total_games} {args.preset} games across {args.workers} parallel Godot workers -> {args.out_dir}",
        flush=True,
    )
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        futs = []
        for i in range(args.workers):
            g = per_worker + (1 if i < rem else 0)
            if g <= 0:
                continue
            futs.append(
                pool.submit(
                    _run_shard,
                    i,
                    args.godot,
                    os.path.abspath(args.project),
                    g,
                    args.preset,
                    args.decks,
                    os.path.abspath(args.out_dir),
                    args.seed + i * 100000,
                    args.eps,
                )
            )
        paths = [f.result() for f in futs]

    total_mb = sum(os.path.getsize(x) for x in paths) / (1024 * 1024)
    print(f"[GEN] Finished {len(paths)} shards ({total_mb:.1f} MB total) in {time.time() - t0:.1f}s!", flush=True)


if __name__ == "__main__":
    main()
