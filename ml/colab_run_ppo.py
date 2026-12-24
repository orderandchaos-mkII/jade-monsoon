"""Runs refined Stage 2 Asymmetric PPO (8 updates, ~16 min) directly inside Colab kernel (keeps kernel BUSY)."""

import os
import subprocess
import sys

WORK_DIR = "/content/jade_monsoon"
GODOT_BIN = open("/content/godot_bin.txt").read().strip()
CKPT_DIR = "/content/checkpoints"
os.makedirs(CKPT_DIR, exist_ok=True)

if os.path.exists("/content/jm_bundle.tar.gz"):
    subprocess.run(["tar", "-xzf", "/content/jm_bundle.tar.gz", "-C", WORK_DIR], check=True)


def run_streamed(cmd: list[str], log_path: str) -> None:
    print(">>>", " ".join(cmd), flush=True)
    env = os.environ.copy()
    env["PYTHONUNBUFFERED"] = "1"
    with open(log_path, "w") as lf:
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
        assert proc.stdout is not None
        for line in proc.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            lf.write(line)
            lf.flush()
        rc = proc.wait()
        if rc != 0:
            raise SystemExit(rc)


run_streamed(
    [
        sys.executable,
        "-u",
        os.path.join(WORK_DIR, "ml/train_ppo.py"),
        "--init-ckpt",
        "/content/bc_best.pt",
        "--godot",
        GODOT_BIN,
        "--project",
        WORK_DIR,
        "--out-dir",
        CKPT_DIR,
        "--workers",
        "4",
        "--updates",
        "8",
        "--steps-per-update",
        "4096",
        "--ppo-epochs",
        "3",
        "--minibatch",
        "128",
        "--lr",
        "6e-5",
        "--ent-coef",
        "0.002",
        "--kl-coef",
        "0.030",
        "--critic-warmup",
        "1",
        "--preset",
        "mixed",
        "--eval-every",
        "2",
        "--eval-pairs",
        "12",
    ],
    "/content/ppo_train.log",
)
