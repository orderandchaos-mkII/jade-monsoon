"""Colab PPO presets. Preview locally with python ml/colab_run_ppo.py round2 --dry-run.

For notebook cells, set JM_PPO_PRESET before executing this file. Round 2 also
honors JM_UPDATES, JM_STEPS, JM_LR, JM_KL, JM_ENT, JM_SEED and JM_INIT_CKPT.
"""

import argparse
from contextlib import contextmanager, nullcontext
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


ROOT = Path("/content")
WORK = ROOT / "jade_monsoon"
CHECKPOINTS = ROOT / "checkpoints"
BEST = CHECKPOINTS / "ppo_best.pt"
LOG = ROOT / "ppo_train.log"
PID = ROOT / "ppo.pid"
PRESETS = ("refined", "detached", "round2", "selfplay")


def checkpoint(preferred: Path, *alternates: Path) -> Path:
    """Preserve the original path in a dry run with no checkpoints available."""
    return next((p for p in (preferred, *alternates) if p.is_file()), preferred)


def build_plan(preset: str, cpus: int, godot: str) -> tuple[list[list[str]], Path | None]:
    def command(script: str, options: dict) -> list[str]:
        args = [sys.executable, "-u", str(WORK / "ml" / script), "--godot", godot, "--project", str(WORK)]
        for key, value in options.items():
            args.extend([f"--{key}", str(value)])
        return args

    bc = checkpoint(ROOT / "bc_best.pt", CHECKPOINTS / "bc_best.pt")
    previous = checkpoint(ROOT / "ppo_init.pt", ROOT / "ppo_best.pt", BEST, ROOT / "ppo_best_final.pt")
    snapshot = None
    options = {
        "out-dir": CHECKPOINTS, "preset": "all", "eval-mode": "all", "workers": 4,
        "steps-per-update": 4096, "ppo-epochs": 3, "minibatch": 128, "eval-pairs": 12,
    }
    if preset == "refined":
        options.update({
            "init-ckpt": bc, "updates": 8, "lr": "6e-5", "ent-coef": "0.002",
            "kl-coef": "0.030", "critic-warmup": 1, "eval-every": 2,
        })
    elif preset == "detached":
        options.update({
            "init-ckpt": checkpoint(CHECKPOINTS / "bc_best.pt", bc), "updates": 20, "lr": "1.2e-4",
            "ent-coef": "0.010", "kl-coef": "0.025", "critic-warmup": 2, "eval-every": 4,
        })
    elif preset in ("round2", "selfplay"):
        options.update({
            "ppo-epochs": 4, "minibatch": 192, "critic-warmup": 0,
            "eval-every": 3, "eval-pairs": 20,
        })
        if preset == "round2":
            updates = int(os.getenv("JM_UPDATES", "12" if cpus >= 6 else "7"))
            options.update({
                "init-ckpt": os.getenv("JM_INIT_CKPT", str(previous)), "bc-ref-ckpt": bc,
                "workers": min(10, max(4, cpus * 2 if cpus <= 4 else cpus)),
                "updates": updates, "steps-per-update": int(os.getenv("JM_STEPS", "6144" if cpus >= 6 else "4096")),
                "lr": os.getenv("JM_LR", "4.5e-5"), "kl-coef": os.getenv("JM_KL", "0.008"),
                "ent-coef": os.getenv("JM_ENT", "0.0015"), "seed": os.getenv("JM_SEED", "3030"),
                "eval-every": 3 if updates >= 9 else 2, "eval-pairs": 20 if cpus >= 6 else 16,
            })
            snapshot = ROOT / "ppo_init.pt"
        else:
            options.update({
                "init-ckpt": previous, "bc-ref-ckpt": previous, "workers": min(10, max(4, cpus)),
                "updates": 12, "steps-per-update": 6144, "lr": "2.0e-5", "ent-coef": "0.0",
                "kl-coef": "0.015", "rollout-temp": "0.75", "selfplay-frac": "0.60",
                "league-frac": "0.25", "seed": "5050",
            })
            snapshot = ROOT / "ppo_best_final.pt"
    else:
        raise ValueError(f"Unknown PPO preset {preset!r}")

    commands = [command("train_ppo.py", options)]
    if preset == "detached":
        for arena, pairs in (("blitz", 14), ("standard", 14), ("campaign", 14)):
            commands.append(command("eval_arena.py", {
                "ckpt": BEST, "workers": 4, "pairs": pairs, "preset": arena, "temp": "0.0",
            }))
    return commands, snapshot


@contextmanager
def training_lock():
    import fcntl  # Colab runs on Linux. Local dry runs need no POSIX APIs.

    # Both modes share a bundle, logs and checkpoints. Lock before touching
    # those files. Never signal the PID recorded by a previous session.
    with PID.open("a+") as pid:
        try:
            fcntl.flock(pid, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit("PPO already running in this workspace.") from None
        yield pid


def run_detached(commands: list[list[str]], pid) -> None:
    # The shell inherits the lock and stops on failure before evaluating.
    with LOG.open("w") as log:
        proc = subprocess.Popen(
            ["/bin/sh", "-ec", "\n".join(shlex.join(cmd) for cmd in commands)],
            stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
            start_new_session=True, pass_fds=(pid.fileno(),),
            env={**os.environ, "PYTHONUNBUFFERED": "1"},
        )
    pid.seek(0)
    pid.truncate()
    pid.write(str(proc.pid))
    print(f"Detached PPO PID={proc.pid} -> {LOG}")


def run_streamed(cmd: list[str], save_log: bool) -> None:
    with (LOG.open("w") if save_log else nullcontext()) as log:
        with subprocess.Popen(
            cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            bufsize=1, env={**os.environ, "PYTHONUNBUFFERED": "1"},
        ) as proc:
            for line in proc.stdout:
                print(line, end="", flush=True)
                if log is not None:
                    print(line, file=log, end="", flush=True)
            if proc.wait():
                raise SystemExit(proc.returncode)


def main(argv=None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("preset", nargs="?", choices=PRESETS, default=os.getenv("JM_PPO_PRESET", "refined"))
    parser.add_argument("--dry-run", action="store_true", help="Print commands without writing files or starting training")
    args = parser.parse_args(argv)
    marker = ROOT / "godot_bin.txt"
    godot = "godot" if args.dry_run and not marker.exists() else marker.read_text().strip()
    commands, snapshot = build_plan(args.preset, os.cpu_count() or 2, godot)
    for cmd in commands:
        print(">>>", shlex.join(cmd), flush=True)
    if args.dry_run:
        if snapshot:
            print(f"After success, copy {BEST} -> {snapshot}")
        return

    with training_lock() as pid:
        WORK.mkdir(parents=True, exist_ok=True)
        CHECKPOINTS.mkdir(parents=True, exist_ok=True)
        bundle = ROOT / "jm_bundle.tar.gz"
        if bundle.exists():
            subprocess.run(["tar", "-xzf", bundle, "-C", WORK], check=True)
        if args.preset == "detached":
            run_detached(commands, pid)
            return
        run_streamed(commands[0], save_log=args.preset == "refined")
        if snapshot:
            shutil.copy2(BEST, snapshot)
            print(f"Saved {snapshot}", flush=True)


if __name__ == "__main__":
    # Raw Colab cells inherit the kernel's arguments instead of script flags.
    main([] if "__file__" not in globals() else None)
