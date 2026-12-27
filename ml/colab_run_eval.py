"""Benchmark the available PPO champion against SkirmishAI and distinct prior checkpoints."""

import filecmp
import os
import subprocess
import sys

WORK_DIR = "/content/jade_monsoon"
GODOT_BIN = open("/content/godot_bin.txt").read().strip()
PREVIOUS = "/content/ppo_init.pt"
CHAMP = next((p for p in (
    "/content/ppo_best_final.pt", "/content/ppo_best.pt", "/content/checkpoints/ppo_best.pt", PREVIOUS,
) if os.path.isfile(p)), None)
if not CHAMP:
    raise SystemExit("Train PPO or upload /content/ppo_best.pt before evaluation.")
BC = "/content/bc_best.pt" if os.path.isfile("/content/bc_best.pt") else "/content/checkpoints/bc_best.pt"
print(f"Evaluating {CHAMP}", flush=True)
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
    print(f"\n>>> Champion vs SkirmishAI ({preset}, {pairs*2} mirrored games)", flush=True)
    run_streamed(
        [
            sys.executable, "-u", os.path.join(WORK_DIR, "ml/eval_arena.py"),
            "--ckpt", CHAMP, "--godot", GODOT_BIN, "--project", WORK_DIR,
            "--workers", workers, "--pairs", str(pairs), "--preset", preset, "--temp", "0.0",
        ]
    )

for name, opp in [("Prior PPO", PREVIOUS), ("Stage-1 BC", BC)]:
    if not os.path.isfile(opp) or filecmp.cmp(CHAMP, opp, shallow=False):
        print(f"Skipping {name} because there is no distinct checkpoint at {opp}.", flush=True)
        continue
    for preset, pairs in [("blitz", 14), ("standard", 14)]:
        print(f"\n>>> Champion vs {name} ({preset}, {pairs*2} mirrored games)", flush=True)
        run_streamed(
            [
                sys.executable, "-u", os.path.join(WORK_DIR, "ml/eval_arena.py"),
                "--ckpt", CHAMP, "--opp-ckpt", opp, "--godot", GODOT_BIN, "--project", WORK_DIR,
                "--workers", workers, "--pairs", str(pairs), "--preset", preset, "--temp", "0.0",
            ]
        )
