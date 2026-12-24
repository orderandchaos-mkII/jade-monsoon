"""Runs Stage 1 Behavior Cloning + Dual Value Pretraining on Colab GPU and evaluates vs SkirmishAI."""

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
        os.path.join(WORK_DIR, "ml/train_bc.py"),
        "--data-glob",
        "/content/shard_*.jmbin",
        "--out",
        os.path.join(CKPT_DIR, "bc_best.pt"),
        "--epochs",
        "10",
        "--batch-size",
        "256",
        "--lr",
        "8e-4",
    ],
    "/content/bc_train.log",
)

run_streamed(
    [
        sys.executable,
        "-u",
        os.path.join(WORK_DIR, "ml/eval_arena.py"),
        "--ckpt",
        os.path.join(CKPT_DIR, "bc_best.pt"),
        "--godot",
        GODOT_BIN,
        "--project",
        WORK_DIR,
        "--workers",
        "4",
        "--pairs",
        "12",
        "--preset",
        "blitz",
        "--temp",
        "0.0",
    ],
    "/content/bc_eval.log",
)
