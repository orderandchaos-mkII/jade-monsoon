"""PPO Round 2 chunk runner: warm-starts from ppo_best.pt (or previous chunk), trains 50/50 Standard+Blitz
with rich zero-sum strategic shaping & dual Blitz+Standard evaluation, auto-scaling workers to VM CPU count."""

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
workers = min(10, max(4, cpus * 2 if cpus <= 4 else cpus))
updates = int(os.environ.get("JM_UPDATES", "12" if cpus >= 6 else "7"))
steps_per_upd = int(os.environ.get("JM_STEPS", "6144" if cpus >= 6 else "4096"))
lr = os.environ.get("JM_LR", "4.5e-5")
kl_coef = os.environ.get("JM_KL", "0.008")
ent_coef = os.environ.get("JM_ENT", "0.0015")
seed = os.environ.get("JM_SEED", "3030")
init_ckpt = os.environ.get("JM_INIT_CKPT", "/content/ppo_init.pt")
eval_every = "3" if updates >= 9 else "2"
eval_pairs = "20" if cpus >= 6 else "16"

print(f"[ROUND 2] CPUs={cpus} -> workers={workers} | updates={updates} x {steps_per_upd} steps | lr={lr} kl={kl_coef}", flush=True)

env = os.environ.copy()
env["PYTHONUNBUFFERED"] = "1"
cmd = [
    sys.executable,
    "-u",
    os.path.join(WORK_DIR, "ml/train_ppo.py"),
    "--init-ckpt",
    init_ckpt,
    "--bc-ref-ckpt",
    "/content/bc_best.pt",
    "--godot",
    GODOT_BIN,
    "--project",
    WORK_DIR,
    "--out-dir",
    CKPT_DIR,
    "--workers",
    str(workers),
    "--updates",
    str(updates),
    "--steps-per-update",
    str(steps_per_upd),
    "--ppo-epochs",
    "4",
    "--minibatch",
    "192",
    "--lr",
    lr,
    "--ent-coef",
    ent_coef,
    "--kl-coef",
    kl_coef,
    "--critic-warmup",
    "0",
    "--preset",
    "mixed",
    "--eval-mode",
    "both",
    "--eval-every",
    eval_every,
    "--eval-pairs",
    eval_pairs,
    "--seed",
    seed,
]
print(">>>", " ".join(cmd), flush=True)
proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
assert proc.stdout is not None
for line in proc.stdout:
    sys.stdout.write(line)
    sys.stdout.flush()
rc = proc.wait()
if rc != 0:
    raise SystemExit(rc)

# Snapshot best into /content/ppo_init.pt so a subsequent chunk resumes seamlessly from best!
best_src = os.path.join(CKPT_DIR, "ppo_best.pt")
if os.path.exists(best_src):
    shutil.copy2(best_src, "/content/ppo_init.pt")
    print(f"[ROUND 2] Promoted {best_src} -> /content/ppo_init.pt", flush=True)
