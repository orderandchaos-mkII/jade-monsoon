"""Runs On-Policy Teacher -> Student Distillation on Colab L4 (10 parallel Godot workers):
1) Collects 160,000 fresh Teacher soft-target decisions across Blitz & Standard (all 14 decks)
2) Trains 105K-param JadeMonsoonStudent (KL + Hard CE + Value MSE) for 20 epochs
3) Exports 205 KB int16 .jmnet binary for pure-GDScript Desktop & WebAssembly runtime
4) Benchmarks distilled Student vs SkirmishAI (56 Blitz + 28 Standard) and vs Teacher (28 Blitz)!
"""

import os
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
steps = 110000 if cpus >= 6 else 65000

cmd = [
    sys.executable,
    "-u",
    os.path.join(WORK_DIR, "ml/distill_student.py"),
    "--teacher",
    "/content/ppo_best.pt",
    "--godot",
    GODOT_BIN,
    "--project",
    WORK_DIR,
    "--workers",
    str(workers),
    "--steps",
    str(steps),
    "--epochs",
    "22",
    "--batch-size",
    "256",
    "--lr",
    "1.5e-3",
    "--temp",
    "1.5",
    "--hidden-dim",
    "128",
    "--out-pt",
    os.path.join(CKPT_DIR, "student_best.pt"),
    "--out-jmnet",
    os.path.join(CKPT_DIR, "neural_student.jmnet"),
    "--seed",
    "7777",
]
print(">>> [DISTILL]", " ".join(cmd), flush=True)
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
