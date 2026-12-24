"""Chunk 3 Trust-Region Self-Play Polish: 85% ML vs ML (60% Self-Play + 25% Strong Neural League) / 15% SkirmishAI,
sharpened rollout temperature (0.75), zero entropy inflation, KL anchored to latest best PPO checkpoint!"""

import os
import shutil
import subprocess
import sys

WORK_DIR = "/content/jade_monsoon"
GODOT_BIN = open("/content/godot_bin.txt").read().strip()
CKPT_DIR = "/content/checkpoints"
os.makedirs(CKPT_DIR, exist_ok=True)

if os.path.exists("/content/jm_bundle.tar.gz"):
    subprocess.run(["tar", "-xzf", "/content/jm_bundle.tar.gz", "-C", WORK_DIR], check=True)

cpus = os.cpu_count() or 2
workers = min(10, max(4, cpus))
init_ckpt = "/content/ppo_init.pt"

cmd = [
    sys.executable,
    "-u",
    os.path.join(WORK_DIR, "ml/train_ppo.py"),
    "--init-ckpt",
    init_ckpt,
    "--bc-ref-ckpt",
    init_ckpt,  # Trust-region KL anchor to latest best PPO model (NOT stale BC!)
    "--godot",
    GODOT_BIN,
    "--project",
    WORK_DIR,
    "--out-dir",
    CKPT_DIR,
    "--workers",
    str(workers),
    "--updates",
    "12",
    "--steps-per-update",
    "6144",
    "--ppo-epochs",
    "4",
    "--minibatch",
    "192",
    "--lr",
    "2.0e-5",
    "--ent-coef",
    "0.0",
    "--kl-coef",
    "0.015",
    "--rollout-temp",
    "0.75",
    "--selfplay-frac",
    "0.60",
    "--league-frac",
    "0.25",
    "--critic-warmup",
    "0",
    "--preset",
    "mixed",
    "--eval-mode",
    "both",
    "--eval-every",
    "3",
    "--eval-pairs",
    "20",
    "--seed",
    "5050",
]
print(">>> [CHUNK 3 — 85% ML vs ML TRUST-REGION POLISH]", " ".join(cmd), flush=True)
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

best_src = os.path.join(CKPT_DIR, "ppo_best.pt")
if os.path.exists(best_src):
    shutil.copy2(best_src, "/content/ppo_best_final.pt")
    print(f"[CHUNK 3] Saved final champion -> /content/ppo_best_final.pt", flush=True)
