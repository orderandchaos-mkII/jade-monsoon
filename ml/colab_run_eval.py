"""Final Champion Benchmark on L4 (10 parallel workers):
1) 84 mirrored games vs SkirmishAI (56 Blitz + 28 Standard) with full 14-deck breakdown
2) Head-to-Head ML vs ML Gauntlet: Champion (Chunk 3) vs Chunk 1 AND vs Stage-1 BC!
"""

import os
import subprocess
import sys

WORK_DIR = "/content/jade_monsoon"
GODOT_BIN = open("/content/godot_bin.txt").read().strip()
CHAMP = "/content/ppo_best_final.pt"
CHUNK1 = "/content/ppo_init.pt"
BC = "/content/bc_best.pt"
workers = str(min(10, max(4, os.cpu_count() or 4)))

if os.path.exists("/content/jm_bundle.tar.gz"):
    subprocess.run(["tar", "-xzf", "/content/jm_bundle.tar.gz", "-C", WORK_DIR], check=True)


def run_streamed(cmd: list[str]) -> None:
    env = os.environ.copy()
    env["PYTHONUNBUFFERED"] = "1"
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
    assert proc.stdout is not None
    for line in proc.stdout:
        sys.stdout.write(line)
        sys.stdout.flush()
    rc = proc.wait()
    if rc != 0:
        raise SystemExit(rc)


for preset, pairs in [("blitz", 28), ("standard", 14)]:
    print(f"\n>>> CHAMPION (Chunk 3) vs SkirmishAI ({preset}, {pairs*2} mirrored games across all 14 decks):", flush=True)
    run_streamed(
        [
            sys.executable, "-u", os.path.join(WORK_DIR, "ml/eval_arena.py"),
            "--ckpt", CHAMP, "--godot", GODOT_BIN, "--project", WORK_DIR,
            "--workers", workers, "--pairs", str(pairs), "--preset", preset, "--temp", "0.0",
        ]
    )

for name, opp in [("Chunk-1 PPO", CHUNK1), ("Stage-1 BC", BC)]:
    for preset, pairs in [("blitz", 14), ("standard", 14)]:
        print(f"\n>>> ML vs ML GAUNTLET: Chunk-3 Champion vs {name} ({preset}, {pairs*2} mirrored games):", flush=True)
        run_streamed(
            [
                sys.executable, "-u", os.path.join(WORK_DIR, "ml/eval_arena.py"),
                "--ckpt", CHAMP, "--opp-ckpt", opp, "--godot", GODOT_BIN, "--project", WORK_DIR,
                "--workers", workers, "--pairs", str(pairs), "--preset", preset, "--temp", "0.0",
            ]
        )
