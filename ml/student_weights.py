"""Read and write the quantized student used by the Godot runtime."""

import os
from pathlib import Path
import struct

import numpy as np
import torch

from model import JadeMonsoonStudent
from protocol import ACTION_DIM, GLOBAL_DIM, GRID_C, PROTOCOL_VERSION

JMNT_MAGIC = b"JMNT"
JMNT_VERSION = PROTOCOL_VERSION
_HEADER = struct.Struct("<4s6i")
_TENSOR = struct.Struct("<if")

STUDENT_TENSOR_ORDER = [
    "state_fc1.weight", "state_fc1.bias",
    "state_fc2.weight", "state_fc2.bias",
    "act_fc1.weight",   "act_fc1.bias",
    "ctx_fc.weight",    "ctx_fc.bias",
    "head_fc1.weight",  "head_fc1.bias",
    "head_fc2.weight",  "head_fc2.bias",
    "val_fc1.weight",   "val_fc1.bias",
    "val_fc2.weight",   "val_fc2.bias",
]


def _tensors(student: JadeMonsoonStudent) -> list[str]:
    return STUDENT_TENSOR_ORDER + [name for name in ("range_weights", "response_weights")
                                   if getattr(student, name) is not None]


def export_jmnet(student: JadeMonsoonStudent, out_path: str, quant_int16: bool = True) -> int:
    """Exports JadeMonsoonStudent into compact little-endian .jmnet binary readable by DistilledNeuralAI.gd."""
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sd = {k: v.detach().cpu().float().contiguous().numpy() for k, v in student.state_dict().items()}
    for name in _tensors(student):
        if not np.isfinite(sd[name]).all():
            raise ValueError(f"Cannot export nonfinite weights for {name}")
    # Bit 0 selects int16. Bit 1 enables ranges. Bit 2 adds reply forecasts.
    qmode = int(quant_int16) | (2 if student.range_weights is not None else 0)
    if student.response_weights is not None:
        qmode |= 4

    with open(out_path, "wb") as f:
        f.write(
            _HEADER.pack(
                JMNT_MAGIC,
                JMNT_VERSION,
                student.grid_c,
                student.global_dim,
                student.action_dim,
                student.hidden_dim,
                qmode,
            )
        )
        for name in _tensors(student):
            arr = sd[name].ravel().astype(np.float32)
            n = int(arr.size)
            if not quant_int16:
                f.write(_TENSOR.pack(n, 1.0))
                f.write(arr.astype("<f4").tobytes())
            else:
                max_abs = float(np.max(np.abs(arr))) if n > 0 else 0.0
                scale = (max_abs / 32767.0) if max_abs > 1e-12 else 1.0
                q = np.clip(np.round(arr / scale), -32767, 32767).astype("<i2")
                f.write(_TENSOR.pack(n, scale))
                f.write(q.tobytes())

    return os.path.getsize(out_path)


def load_student(weights: Path) -> JadeMonsoonStudent:
    """Evaluate the actual shipped weights, including their quantization."""
    with weights.open("rb") as f:
        def read_header(layout: struct.Struct) -> tuple:
            raw = f.read(layout.size)
            if len(raw) != layout.size:
                raise ValueError(f"Truncated model header in {weights}")
            return layout.unpack(raw)

        magic, version, channels, gdim, adim, hidden, mode = read_header(_HEADER)
        if (magic, version, channels, gdim, adim) != (JMNT_MAGIC, JMNT_VERSION, GRID_C, GLOBAL_DIM, ACTION_DIM):
            raise ValueError(f"Unexpected model schema in {weights}")
        if mode not in (0, 1, 2, 3, 6, 7) or not 2 <= hidden <= weights.stat().st_size ** 0.5:
            raise ValueError(f"Invalid model dimensions or encoding in {weights}")
        student = JadeMonsoonStudent(hidden_dim=hidden, use_ranges=bool(mode & 2), use_responses=bool(mode & 4))
        tensors = student.state_dict()
        for name in _tensors(student):
            size, scale = read_header(_TENSOR)
            if size != tensors[name].numel():
                raise ValueError(f"Unexpected shape for {name}")
            raw = np.fromfile(f, dtype="<i2" if mode & 1 else "<f4", count=size)
            if raw.size != size or not np.isfinite(scale) or scale <= 0:
                raise ValueError(f"Invalid student weights for {name}")
            data = raw.astype(np.float32) * scale if mode & 1 else raw
            if not np.isfinite(data).all():
                raise ValueError(f"Nonfinite student weights for {name}")
            tensors[name] = torch.from_numpy(data).view_as(tensors[name])
        if f.read(1):
            raise ValueError(f"Trailing model data in {weights}")
    student.load_state_dict(tensors)
    return student.eval()
