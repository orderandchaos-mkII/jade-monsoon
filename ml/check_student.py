"""Check Godot's scores across decisions in a fixed-seed game against the PyTorch student."""

import argparse
from copy import deepcopy
from pathlib import Path
import struct

import numpy as np
import torch

from model import JadeMonsoonStudent
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W
from student_weights import load_student


@torch.inference_mode()
def compare(student: JadeMonsoonStudent, dump: Path) -> None:
    # Accumulate linear layers at higher precision for the reference. PyTorch's
    # float32 kernels and Godot's four-wide blocks sum in different orders.
    reference = deepcopy(student).double()
    end = dump.stat().st_size
    decisions = actions = 0
    error = probability_error = 0.0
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
            grid, state = read(1, GRID_C, GRID_H, GRID_W), read(1, GLOBAL_DIM)
            features = read(1, count, ACTION_DIM)
            coords = read(1, count, COORD_DIM, dtype="<i4")
            mask = torch.ones((1, count), dtype=torch.bool)
            ref = reference(grid.double(), state.double(), features.double(), coords, mask)
            expected = ref["logits"].float()
            torch.testing.assert_close(logits, expected, atol=1e-5, rtol=1e-5)
            error = max(error, (logits - expected).abs().max().item())

            # The normal training/evaluation path must also choose the same
            # move and agree on the distribution, including close decisions.
            scores = student(grid, state, features, coords, mask)
            for result in (ref, scores):
                torch.testing.assert_close(torch.tensor([value]), result["v_obs"], atol=1e-5, rtol=1e-5)
                torch.testing.assert_close(logits.argmax(), result["logits"].argmax())
            probs, actual = scores["logits"].softmax(-1), logits.softmax(-1)
            torch.testing.assert_close(probs, actual, atol=1e-5, rtol=1e-5)
            probability_error = max(probability_error, (probs - actual).abs().max().item())
            actions += count
            decisions += 1
    if not decisions:
        raise ValueError("Empty decision dump")
    print(f"[PASS] {actions} logits, {decisions} decisions and values match PyTorch "
          f"(max reference logit error {error:.2g}, float32 probability error {probability_error:.2g})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dump", type=Path, help="Output of test_student_parity.gd --dump-parity=PATH")
    parser.add_argument("--weights", type=Path, default=Path(__file__).resolve().parents[1] / "data/neural_student.jmnet")
    args = parser.parse_args()
    compare(load_student(args.weights), args.dump)
