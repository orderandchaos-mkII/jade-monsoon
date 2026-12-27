"""Check Godot's scores for a fixed-seed decision against the PyTorch student."""

import argparse
from pathlib import Path
import struct

import numpy as np
import torch

from distill_student import JMNT_MAGIC, JMNT_VERSION, STUDENT_TENSOR_ORDER
from model import JadeMonsoonStudent
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W


def load_student(weights: Path) -> JadeMonsoonStudent:
    """Evaluate the actual shipped weights, including their quantization."""
    with weights.open("rb") as f:
        magic, version, channels, gdim, adim, hidden, mode = struct.unpack("<4s6i", f.read(28))
        if (magic, version, channels, gdim, adim) != (JMNT_MAGIC, JMNT_VERSION, GRID_C, GLOBAL_DIM, ACTION_DIM):
            raise ValueError(f"Unexpected model schema in {weights}")
        if mode not in (0, 1) or not 2 <= hidden <= weights.stat().st_size ** 0.5:
            raise ValueError(f"Invalid model dimensions or encoding in {weights}")
        student = JadeMonsoonStudent(hidden_dim=hidden)
        tensors = student.state_dict()
        for name in STUDENT_TENSOR_ORDER:
            size, scale = struct.unpack("<if", f.read(8))
            if size != tensors[name].numel():
                raise ValueError(f"Unexpected shape for {name}")
            raw = np.fromfile(f, dtype="<i2" if mode else "<f4", count=size)
            data = raw.astype(np.float32) * scale if mode else raw
            tensors[name] = torch.from_numpy(data).view_as(tensors[name])
        if f.read(1):
            raise ValueError(f"Trailing model data in {weights}")
    student.load_state_dict(tensors)
    return student.eval()


@torch.inference_mode()
def compare(student: JadeMonsoonStudent, dump: Path) -> None:
    with dump.open("rb") as f:
        count, value = struct.unpack("<if", f.read(8))
        if count < 2:
            raise ValueError("Expected a decision with multiple actions")

        def read(*shape: int, dtype: str = "<f4") -> torch.Tensor:
            data = np.fromfile(f, dtype=dtype, count=int(np.prod(shape)))
            return torch.from_numpy(data.reshape(shape))

        logits = read(1, count)
        scores = student(
            read(1, GRID_C, GRID_H, GRID_W), read(1, GLOBAL_DIM),
            read(1, count, ACTION_DIM), read(1, count, COORD_DIM, dtype="<i4"),
            torch.ones((1, count), dtype=torch.bool),
        )
        if f.read(1):
            raise ValueError("Unexpected trailing data in decision dump")

    # GDScript accumulates in double precision before storing float32 outputs.
    torch.testing.assert_close(logits, scores["logits"], atol=1e-5, rtol=1e-5)
    torch.testing.assert_close(torch.tensor([value]), scores["v_obs"], atol=1e-5, rtol=1e-5)
    torch.testing.assert_close(logits.argmax(), scores["logits"].argmax())
    error = (logits - scores["logits"]).abs().max().item()
    print(f"[PASS] {count} logits, best action and value match PyTorch (max logit error {error:.2g})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dump", type=Path, help="Output of test_student_parity.gd --dump-parity=PATH")
    parser.add_argument("--weights", type=Path, default=Path(__file__).resolve().parents[1] / "data/neural_student.jmnet")
    args = parser.parse_args()
    compare(load_student(args.weights), args.dump)
