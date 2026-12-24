"""Launches Stage 2 Asymmetric PPO detached in the background on Colab VM so websocket drops never interrupt training."""

import os
import subprocess
import sys

WORK_DIR = "/content/jade_monsoon"
GODOT_BIN = open("/content/godot_bin.txt").read().strip()
CKPT_DIR = "/content/checkpoints"
LOG_PATH = "/content/ppo_train.log"
PID_PATH = "/content/ppo.pid"

if os.path.exists("/content/jm_bundle.tar.gz"):
    subprocess.run(["tar", "-xzf", "/content/jm_bundle.tar.gz", "-C", WORK_DIR], check=True)

# Kill any previous detached trainer if still alive
if os.path.exists(PID_PATH):
    try:
        old_pid = int(open(PID_PATH).read().strip())
        os.kill(old_pid, 15)
    except Exception:
        pass

runner_code = f"""
import os, subprocess, sys
os.environ["PYTHONUNBUFFERED"] = "1"
cmd_ppo = [
    sys.executable, "-u", "{WORK_DIR}/ml/train_ppo.py",
    "--init-ckpt", "{CKPT_DIR}/bc_best.pt",
    "--godot", "{GODOT_BIN}",
    "--project", "{WORK_DIR}",
    "--out-dir", "{CKPT_DIR}",
    "--workers", "4",
    "--updates", "20",
    "--steps-per-update", "4096",
    "--ppo-epochs", "3",
    "--minibatch", "128",
    "--lr", "1.2e-4",
    "--ent-coef", "0.010",
    "--kl-coef", "0.025",
    "--critic-warmup", "2",
    "--preset", "mixed",
    "--eval-every", "4",
    "--eval-pairs", "12",
]
rc = subprocess.call(cmd_ppo)
if rc != 0:
    print(f"PPO EXITED WITH CODE {{rc}}", flush=True)
    sys.exit(rc)

for preset, pairs in [("blitz", 20), ("standard", 10)]:
    print(f"\\n>>> FINAL EVAL ({{preset}}, {{pairs*2}} mirrored games):", flush=True)
    subprocess.call([
        sys.executable, "-u", "{WORK_DIR}/ml/eval_arena.py",
        "--ckpt", "{CKPT_DIR}/ppo_best.pt",
        "--godot", "{GODOT_BIN}",
        "--project", "{WORK_DIR}",
        "--workers", "4",
        "--pairs", str(pairs),
        "--preset", preset,
        "--temp", "0.0",
    ])
print("\\n=== ALL TRAINING & EVAL COMPLETE ===", flush=True)
"""

with open("/content/run_ppo_bg.py", "w") as f:
    f.write(runner_code)

env = os.environ.copy()
env["PYTHONUNBUFFERED"] = "1"
lf = open(LOG_PATH, "w")
proc = subprocess.Popen(
    [sys.executable, "-u", "/content/run_ppo_bg.py"],
    stdout=lf,
    stderr=subprocess.STDOUT,
    start_new_session=True,
    env=env,
)
with open(PID_PATH, "w") as f:
    f.write(str(proc.pid))

print(f"Launched detached PPO trainer PID={proc.pid} -> {LOG_PATH}")
