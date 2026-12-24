"""Binary protocol, BC dataset reader, and parallel headless Godot worker pool."""

from __future__ import annotations

import gzip
import os
import socket
import struct
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from typing import Iterator, List, Optional, Tuple

import numpy as np

MAGIC_BC = b"JMBC"
PROTOCOL_VERSION = 1

GRID_C = 42
GRID_H = 11
GRID_W = 16
GRID_SIZE = GRID_C * GRID_H * GRID_W  # 7392
GLOBAL_DIM = 64
CRITIC_DIM = 40
ACTION_DIM = 68
COORD_DIM = 4

CMD_RESET = 1
CMD_STEP = 2
CMD_INFO = 3
CMD_QUIT = 4

PRESET_TO_ID = {"blitz": 0, "standard": 1, "campaign": 2}


@dataclass
class StepObs:
    done: bool
    player_idx: int
    winner: int
    round_num: int
    vp0: int
    vp1: int
    hq0_hp: float
    hq1_hp: float
    n_actions: int
    step_ok: bool
    grid: Optional[np.ndarray] = None          # (42, 11, 16) float32
    global_vec: Optional[np.ndarray] = None    # (64,) float32
    critic_vec: Optional[np.ndarray] = None    # (40,) float32
    action_feats: Optional[np.ndarray] = None  # (N, 68) float32
    action_coords: Optional[np.ndarray] = None # (N, 4) int32


@dataclass
class BCRecord:
    n_actions: int
    chosen_idx: int
    player_idx: int
    is_expert: int
    outcome: float
    grid: np.ndarray           # (42, 11, 16) float32
    global_vec: np.ndarray     # (64,) float32
    critic_vec: np.ndarray     # (40,) float32
    action_feats: np.ndarray   # (N, 68) float32
    action_coords: np.ndarray  # (N, 4) int32


def iter_bc_file(path: str) -> Iterator[BCRecord]:
    """Streams all step records from a gzip-chunked .jmbin dataset file."""
    with open(path, "rb") as f:
        magic = f.read(4)
        if magic != MAGIC_BC:
            raise ValueError(f"Invalid BC file magic in {path}: {magic!r}")
        hdr = struct.unpack("<7i", f.read(28))
        ver, gc, gh, gw, gdim, cdim, adim = hdr
        if (ver, gc, gh, gw, gdim, cdim, adim) != (
            PROTOCOL_VERSION,
            GRID_C,
            GRID_H,
            GRID_W,
            GLOBAL_DIM,
            CRITIC_DIM,
            ACTION_DIM,
        ):
            raise ValueError(f"Schema mismatch in {path}: {hdr}")

        grid_bytes = GRID_SIZE * 4
        global_bytes = GLOBAL_DIM * 4
        critic_bytes = CRITIC_DIM * 4

        while True:
            raw_len = f.read(4)
            if len(raw_len) < 4:
                break
            (comp_len,) = struct.unpack("<I", raw_len)
            if comp_len == 0:
                break
            comp = f.read(comp_len)
            if len(comp) < comp_len:
                break
            chunk = gzip.decompress(comp)
            mv = memoryview(chunk)
            off = 0
            (n_steps,) = struct.unpack_from("<i", mv, off)
            off += 4
            for _ in range(n_steps):
                n_act, chosen_idx, pidx, is_exp, outcome = struct.unpack_from("<4if", mv, off)
                off += 20
                grid = np.frombuffer(mv[off : off + grid_bytes], dtype="<f4").reshape(GRID_C, GRID_H, GRID_W).copy()
                off += grid_bytes
                gvec = np.frombuffer(mv[off : off + global_bytes], dtype="<f4").copy()
                off += global_bytes
                cvec = np.frombuffer(mv[off : off + critic_bytes], dtype="<f4").copy()
                off += critic_bytes
                af_bytes = n_act * ACTION_DIM * 4
                afeats = np.frombuffer(mv[off : off + af_bytes], dtype="<f4").reshape(n_act, ACTION_DIM).copy()
                off += af_bytes
                ac_bytes = n_act * COORD_DIM * 4
                acoords = np.frombuffer(mv[off : off + ac_bytes], dtype="<i4").reshape(n_act, COORD_DIM).copy()
                off += ac_bytes
                yield BCRecord(
                    n_actions=n_act,
                    chosen_idx=chosen_idx,
                    player_idx=pidx,
                    is_expert=is_exp,
                    outcome=outcome,
                    grid=grid,
                    global_vec=gvec,
                    critic_vec=cvec,
                    action_feats=afeats,
                    action_coords=acoords,
                )


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray(n)
    mv = memoryview(buf)
    got = 0
    while got < n:
        chunk = sock.recv_into(mv[got:], n - got)
        if chunk == 0:
            raise ConnectionError("Godot worker socket closed unexpectedly")
        got += chunk
    return bytes(buf)


class GodotEnvWorker:
    """Single headless Godot process serving a Jade Monsoon match over localhost binary TCP."""

    def __init__(self, godot_bin: str, project_dir: str, port: Optional[int] = None, startup_timeout: float = 30.0):
        self.godot_bin = godot_bin
        self.project_dir = os.path.abspath(project_dir)
        self.port = port or _find_free_port()
        self.proc: Optional[subprocess.Popen] = None
        self.sock: Optional[socket.socket] = None
        self.num_decks: int = 14
        self._start(startup_timeout)

    def _start(self, timeout: float) -> None:
        cmd = [
            self.godot_bin,
            "--headless",
            "--path",
            self.project_dir,
            "--script",
            "res://tools/ml_worker.gd",
            "--",
            "--mode=server",
            f"--port={self.port}",
        ]
        self.proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )
        t0 = time.time()
        ready = False
        lines = []
        while time.time() - t0 < timeout:
            if self.proc.poll() is not None:
                rem = self.proc.stdout.read() if self.proc.stdout else ""
                raise RuntimeError(f"Godot worker exited early (code={self.proc.returncode}): {''.join(lines)}{rem}")
            line = self.proc.stdout.readline() if self.proc.stdout else ""
            if line:
                lines.append(line)
                if "READY 127.0.0.1:" in line:
                    ready = True
                    break
            else:
                time.sleep(0.01)
        if not ready:
            self.close()
            raise TimeoutError(f"Godot worker did not become ready within {timeout}s: {''.join(lines)}")

        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.connect(("127.0.0.1", self.port))
        self.sock = sock
        info = self.info()
        self.num_decks = info["num_decks"]

    def _rpc(self, payload: bytes) -> bytes:
        assert self.sock is not None
        self.sock.sendall(struct.pack("<I", len(payload)) + payload)
        (resp_len,) = struct.unpack("<I", _recv_exact(self.sock, 4))
        return _recv_exact(self.sock, resp_len)

    def info(self) -> dict:
        raw = self._rpc(struct.pack("<B", CMD_INFO))
        ver, gc, gh, gw, gdim, cdim, adim, ndecks = struct.unpack("<8i", raw)
        return {
            "version": ver,
            "grid_c": gc,
            "grid_h": gh,
            "grid_w": gw,
            "global_dim": gdim,
            "critic_dim": cdim,
            "action_dim": adim,
            "num_decks": ndecks,
        }

    def reset(
        self,
        seed: int,
        preset: str = "blitz",
        deck0: int = 0,
        deck1: int = 1,
        opp_mode: int = 0,
        include_critic: bool = True,
    ) -> StepObs:
        pid = PRESET_TO_ID.get(preset, 0)
        payload = struct.pack(
            "<B5iB",
            CMD_RESET,
            int(seed) & 0x7FFFFFFF,
            pid,
            int(deck0),
            int(deck1),
            int(opp_mode),
            1 if include_critic else 0,
        )
        return self._unpack_step(self._rpc(payload))

    def step(self, action_idx: int, include_critic: bool = True) -> StepObs:
        payload = struct.pack("<BiB", CMD_STEP, int(action_idx), 1 if include_critic else 0)
        return self._unpack_step(self._rpc(payload))

    @staticmethod
    def _unpack_step(raw: bytes) -> StepObs:
        mv = memoryview(raw)
        # [u8 done][i32 pidx][i32 winner][i32 round][i32 vp0][i32 vp1][f32 hq0][f32 hq1][i32 n_act][u8 step_ok]
        done_b, pidx, winner, rnd, vp0, vp1, hq0, hq1, n_act, ok_b = struct.unpack_from("<B5i2fiB", mv, 0)
        off = 34
        done = done_b != 0
        if done:
            return StepObs(
                done=True,
                player_idx=pidx,
                winner=winner,
                round_num=rnd,
                vp0=vp0,
                vp1=vp1,
                hq0_hp=hq0,
                hq1_hp=hq1,
                n_actions=0,
                step_ok=ok_b != 0,
            )

        grid_bytes = GRID_SIZE * 4
        global_bytes = GLOBAL_DIM * 4
        critic_bytes = CRITIC_DIM * 4
        af_bytes = n_act * ACTION_DIM * 4
        ac_bytes = n_act * COORD_DIM * 4

        grid = np.frombuffer(mv[off : off + grid_bytes], dtype="<f4").reshape(GRID_C, GRID_H, GRID_W).copy()
        off += grid_bytes
        gvec = np.frombuffer(mv[off : off + global_bytes], dtype="<f4").copy()
        off += global_bytes
        cvec = np.frombuffer(mv[off : off + critic_bytes], dtype="<f4").copy()
        off += critic_bytes
        afeats = np.frombuffer(mv[off : off + af_bytes], dtype="<f4").reshape(n_act, ACTION_DIM).copy()
        off += af_bytes
        acoords = np.frombuffer(mv[off : off + ac_bytes], dtype="<i4").reshape(n_act, COORD_DIM).copy()
        return StepObs(
            done=False,
            player_idx=pidx,
            winner=winner,
            round_num=rnd,
            vp0=vp0,
            vp1=vp1,
            hq0_hp=hq0,
            hq1_hp=hq1,
            n_actions=n_act,
            step_ok=ok_b != 0,
            grid=grid,
            global_vec=gvec,
            critic_vec=cvec,
            action_feats=afeats,
            action_coords=acoords,
        )

    def close(self) -> None:
        if self.sock is not None:
            try:
                self._rpc(struct.pack("<B", CMD_QUIT))
            except Exception:
                pass
            try:
                self.sock.close()
            except Exception:
                pass
            self.sock = None
        if self.proc is not None:
            try:
                self.proc.wait(timeout=3)
            except Exception:
                self.proc.kill()
            self.proc = None


class ParallelGodotEnv:
    """Runs N headless Godot workers in parallel for batched RL rollouts and fast evaluation."""

    def __init__(self, n_workers: int, godot_bin: str, project_dir: str):
        self.n_workers = n_workers
        self.pool = ThreadPoolExecutor(max_workers=n_workers)
        futs = [self.pool.submit(GodotEnvWorker, godot_bin, project_dir) for _ in range(n_workers)]
        self.workers: List[GodotEnvWorker] = [f.result() for f in futs]
        self.num_decks = self.workers[0].num_decks

    def reset_many(self, specs: List[Tuple[int, str, int, int, int, bool]]) -> List[StepObs]:
        futs = [
            self.pool.submit(w.reset, seed, preset, d0, d1, opp, crit)
            for w, (seed, preset, d0, d1, opp, crit) in zip(self.workers, specs)
        ]
        return [f.result() for f in futs]

    def reset_one(self, idx: int, seed: int, preset: str, d0: int, d1: int, opp_mode: int, include_critic: bool) -> StepObs:
        return self.workers[idx].reset(seed, preset, d0, d1, opp_mode, include_critic)

    def step_many(self, indices: List[int], actions: List[int], include_critic: bool = True) -> List[StepObs]:
        futs = [
            self.pool.submit(self.workers[idx].step, act, include_critic)
            for idx, act in zip(indices, actions)
        ]
        return [f.result() for f in futs]

    def close(self) -> None:
        for w in self.workers:
            w.close()
        self.pool.shutdown(wait=False)
