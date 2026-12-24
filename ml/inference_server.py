"""Lightweight localhost binary TCP inference server for Desktop Jade Monsoon.

Protocol (little-endian):
  Request:  [u32 payload_len][i32 n_actions][f32 * GRID_SIZE][f32 * GLOBAL_DIM][f32 * n_actions * ACTION_DIM][i32 * n_actions * 4]
  Response: [u32 payload_len=8][i32 best_action_idx][f32 win_prob_0_to_1]
"""

from __future__ import annotations

import argparse
import socket
import struct
import time

import numpy as np
import torch
from torch.distributions import Categorical

from eval_arena import load_teacher_checkpoint
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W, GRID_SIZE


def _recv_exact(conn: socket.socket, n: int) -> bytes:
    buf = bytearray(n)
    mv = memoryview(buf)
    got = 0
    while got < n:
        chunk = conn.recv_into(mv[got:], n - got)
        if chunk == 0:
            raise ConnectionError("Client closed connection")
        got += chunk
    return bytes(buf)


def handle_client(conn: socket.socket, model, device: torch.device, temperature: float) -> None:
    conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    grid_bytes = GRID_SIZE * 4
    global_bytes = GLOBAL_DIM * 4
    while True:
        try:
            hdr = _recv_exact(conn, 4)
        except ConnectionError:
            break
        (plen,) = struct.unpack("<I", hdr)
        if plen < 4:
            break
        body = _recv_exact(conn, plen)
        mv = memoryview(body)
        (n_act,) = struct.unpack_from("<i", mv, 0)
        off = 4
        grid = np.frombuffer(mv[off : off + grid_bytes], dtype="<f4").reshape(1, GRID_C, GRID_H, GRID_W).copy()
        off += grid_bytes
        gvec = np.frombuffer(mv[off : off + global_bytes], dtype="<f4").reshape(1, GLOBAL_DIM).copy()
        off += global_bytes
        af_bytes = n_act * ACTION_DIM * 4
        afeats = np.frombuffer(mv[off : off + af_bytes], dtype="<f4").reshape(1, n_act, ACTION_DIM).copy()
        off += af_bytes
        ac_bytes = n_act * COORD_DIM * 4
        acoords = np.frombuffer(mv[off : off + ac_bytes], dtype="<i4").reshape(1, n_act, COORD_DIM).copy()

        amask = np.ones((1, n_act), dtype=np.bool_)
        t0 = time.perf_counter()
        with torch.no_grad():
            out = model(
                torch.from_numpy(grid).to(device),
                torch.from_numpy(gvec).to(device),
                torch.from_numpy(afeats).to(device),
                torch.from_numpy(acoords).long().to(device),
                torch.from_numpy(amask).to(device),
                critic_vec=None,
            )
            logits = out["logits"].float()
            v_obs = float(out["v_obs"].float().item())
            if temperature <= 1e-5:
                chosen = int(logits.argmax(dim=-1).item())
            else:
                chosen = int(Categorical(logits=logits / temperature).sample().item())
        ms = (time.perf_counter() - t0) * 1000.0
        win_prob = 0.5 * (v_obs + 1.0)
        resp = struct.pack("<Iif", 8, chosen, win_prob)
        conn.sendall(resp)
        print(f"  [infer] n_act={n_act:3d} -> idx={chosen:3d} | win_prob={win_prob*100:4.1f}% | {ms:.1f}ms", flush=True)


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--ckpt", type=str, default="ml/checkpoints/ppo_best.pt")
    p.add_argument("--host", type=str, default="127.0.0.1")
    p.add_argument("--port", type=int, default=5577)
    p.add_argument("--temp", type=float, default=0.05)
    p.add_argument("--device", type=str, default="auto")
    args = p.parse_args()

    if args.device == "auto":
        # For batch_size=1 turn-by-turn desktop inference, CPU runs in ~20ms and avoids macOS Metal shader version mismatches.
        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    else:
        device = torch.device(args.device)

    model, ckpt = load_teacher_checkpoint(args.ckpt, device)
    ev = ckpt.get("eval", {})
    print(f"[JadeMonsoon NeuralAI Server] Loaded {args.ckpt} on {device} (eval={ev})")
    print(f"[JadeMonsoon NeuralAI Server] Listening on {args.host}:{args.port} (temp={args.temp})")

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((args.host, args.port))
    srv.listen(4)
    try:
        while True:
            conn, addr = srv.accept()
            print(f"  [client connected] {addr}")
            try:
                handle_client(conn, model, device, args.temp)
            finally:
                conn.close()
                print(f"  [client disconnected] {addr}")
    except KeyboardInterrupt:
        print("\nShutting down NeuralAI server.")
    finally:
        srv.close()


if __name__ == "__main__":
    main()
