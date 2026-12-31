"""Lightweight localhost binary TCP inference server for Desktop Jade Monsoon.

Protocol (little-endian):
  Request:  [u32 payload_len][i32 version][i32 n_actions][f32 * GRID_SIZE][f32 * GLOBAL_DIM][f32 * n_actions * ACTION_DIM][i32 * n_actions * 4]
            Optional [u8 * n_actions] for battery orders that cost a visible shot.
  Response: [u32 payload_len=8][i32 best_action_idx][f32 v_obs]
The signed value estimate is uncalibrated and only used for diagnostics.
"""

from __future__ import annotations

import argparse
import socket
import struct
import time

if __package__:
    from .protocol import (MAX_FRAME_BYTES, PROTOCOL_VERSION, observation_bytes, recv_exact,
                           unpack_observation, unpack_smoke_options)
else:
    from protocol import (MAX_FRAME_BYTES, PROTOCOL_VERSION, observation_bytes, recv_exact,
                          unpack_observation, unpack_smoke_options)


def _predict(model, device, temperature: float, data: bytes, n_act: int, *, smoke=None) -> tuple[int, float]:
    import torch
    from torch.distributions import Categorical

    grid, gvec, _, features, coords = unpack_observation(memoryview(data), n_act, critic=False)
    with torch.no_grad():
        out = model(
            torch.from_numpy(grid[None]).to(device),
            torch.from_numpy(gvec[None]).to(device),
            torch.from_numpy(features[None]).to(device),
            torch.from_numpy(coords[None]).long().to(device),
            torch.ones((1, n_act), dtype=torch.bool, device=device),
            critic_vec=None,
        )
        logits = out["logits"].float()
        if smoke is not None:
            from eval_arena import order_logits
            logits = order_logits(logits, torch.from_numpy(smoke[None]).to(device), greedy=temperature <= 1e-5)
        if temperature <= 1e-5:
            chosen = int(logits.argmax(dim=-1).item())
        else:
            chosen = int(Categorical(logits=logits / temperature).sample().item())
        return chosen, float(out["v_obs"].float().item())


def handle_client(conn: socket.socket, model, device, temperature: float) -> None:
    """Drop incomplete frames and broken connections without stopping the listener."""
    try:
        if conn.family in (socket.AF_INET, socket.AF_INET6):
            conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    except OSError:
        return
    while True:
        try:
            # Allow time for a human turn. A frame already in transit has a shorter budget.
            (length,) = struct.unpack("<I", recv_exact(conn, 4, time.monotonic() + 120.0))
            if not 8 <= length <= MAX_FRAME_BYTES:
                return
            deadline = time.monotonic() + 5.0
            version, n_act = struct.unpack("<ii", recv_exact(conn, 8, deadline))
            size = observation_bytes(n_act, critic=False)
            if version != PROTOCOL_VERSION or n_act <= 0 or length - 8 not in (size, size + n_act):
                return
            data = recv_exact(conn, size, deadline)
            smoke = None
            if length > 8 + size:
                smoke = unpack_smoke_options(memoryview(recv_exact(conn, n_act, deadline)), n_act)
        except (OSError, ValueError):
            return

        t0 = time.perf_counter()
        chosen, value = _predict(model, device, temperature, data, n_act, smoke=smoke)
        ms = (time.perf_counter() - t0) * 1000.0
        try:
            conn.settimeout(5.0)
            conn.sendall(struct.pack("<Iif", 8, chosen, value))
        except OSError:
            return
        print(f"  [infer] n_act={n_act:3d} -> idx={chosen:3d} | value={value:+.3f} | {ms:.1f}ms", flush=True)


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--ckpt", type=str, default="ml/checkpoints/alternating/ppo_best.pt")
    p.add_argument("--host", type=str, default="127.0.0.1")
    p.add_argument("--port", type=int, default=5577)
    p.add_argument("--temp", type=float, default=0.05)
    p.add_argument("--device", type=str, default="auto")
    args = p.parse_args()

    import torch
    from eval_arena import load_policy

    if args.device == "auto":
        # For batch_size=1 turn-by-turn desktop inference, CPU runs in ~20ms and avoids macOS Metal shader version mismatches.
        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    else:
        device = torch.device(args.device)

    model = load_policy(args.ckpt, device)
    model.eval()
    print(f"[JadeMonsoon NeuralAI Server] Loaded {args.ckpt} on {device}")

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind((args.host, args.port))
        srv.listen(4)
        print(f"[JadeMonsoon NeuralAI Server] Listening on {args.host}:{args.port} (temp={args.temp})", flush=True)
        while True:
            try:
                conn, addr = srv.accept()
            except ConnectionError:
                continue
            with conn:
                print(f"  [client connected] {addr}")
                handle_client(conn, model, device, args.temp)
            print(f"  [client disconnected] {addr}")
    except KeyboardInterrupt:
        print("\nShutting down NeuralAI server.")
    finally:
        srv.close()


if __name__ == "__main__":
    main()
