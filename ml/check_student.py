"""Check Godot's scores across decisions in a fixed-seed game against the PyTorch student."""

import argparse
from pathlib import Path
import struct

import numpy as np
import torch

from model import JadeMonsoonStudent
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W
from student_weights import load_student


@torch.inference_mode()
def compare(student: JadeMonsoonStudent, dump: Path) -> None:
    end = dump.stat().st_size
    decisions = actions = 0
    error = 0.0
    with dump.open("rb") as f:
        def read(*shape: int, dtype: str = "<f4") -> torch.Tensor:
            data = np.fromfile(f, dtype=dtype, count=int(np.prod(shape)))
            return torch.from_numpy(data.reshape(shape))

        while f.tell() < end:
            header = f.read(8)
            if len(header) != 8:
                raise ValueError("Incomplete decision header")
            count, value = struct.unpack("<if", header)
            if count < 2 or count * (ACTION_DIM + COORD_DIM + 1) * 4 > end - f.tell():
                raise ValueError("Invalid action count in decision dump")
            logits = read(1, count)
            scores = student(
                read(1, GRID_C, GRID_H, GRID_W), read(1, GLOBAL_DIM),
                read(1, count, ACTION_DIM), read(1, count, COORD_DIM, dtype="<i4"),
                torch.ones((1, count), dtype=torch.bool),
            )
            # Packed four-wide dot products and PyTorch reduce in different orders.
            torch.testing.assert_close(logits, scores["logits"], atol=1e-5, rtol=1e-5)
            torch.testing.assert_close(torch.tensor([value]), scores["v_obs"], atol=1e-5, rtol=1e-5)
            torch.testing.assert_close(logits.argmax(), scores["logits"].argmax())
            error = max(error, (logits - scores["logits"]).abs().max().item())
            actions += count
            decisions += 1
    if not decisions:
        raise ValueError("Empty decision dump")
    print(f"[PASS] {actions} logits, {decisions} decisions and values match PyTorch (max logit error {error:.2g})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dump", type=Path, help="Output of test_student_parity.gd --dump-parity=PATH")
    parser.add_argument("--weights", type=Path, default=Path(__file__).resolve().parents[1] / "data/neural_student.jmnet")
    args = parser.parse_args()
    compare(load_student(args.weights), args.dump)
