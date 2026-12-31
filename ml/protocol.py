"""Binary protocol, BC dataset reader, and parallel headless Godot worker pool."""

from __future__ import annotations

import gzip
import os
import socket
import struct
import subprocess
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack, suppress
from dataclasses import dataclass
from threading import Event, Thread
from typing import Iterator, List, Optional, Tuple

import numpy as np

MAGIC_BC = b"JMBC"
PROTOCOL_VERSION = 2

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
REQUEST_SMOKE_OPTIONS = 2
SOLO_RIVALS = ("strategist", "warden", "blitz")


PRESET_TO_ID = {"blitz": 0, "standard": 1, "campaign": 2}

_SCHEMA = (PROTOCOL_VERSION, GRID_C, GRID_H, GRID_W, GLOBAL_DIM, CRITIC_DIM, ACTION_DIM)
_RECORD = struct.Struct("<4if")
_STEP = struct.Struct("<B5i2fiB")
# Live observations are normally tens of KiB. Never allocate an unchecked u32 frame.
MAX_FRAME_BYTES = 16 * 1024 * 1024


def solo_mode(style: str, seat: int) -> int:
    """Worker opponent code for the chosen Solo style and learner seat."""
    if seat not in (0, 1):
        raise ValueError("Learner seat must be 0 or 1")
    return 3 + 2 * SOLO_RIVALS.index(style) + seat


class WorkerStepError(RuntimeError):
    """The engine rejected an action or reset. Its fallback cannot label a rollout."""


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
    smoke_options: Optional[np.ndarray] = None  # (N,) uint8, separate from model inputs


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


def rollout_layout(preset: str, seed: int) -> Tuple[str, int]:
    """Alternate seats on each map independently of the map rotation."""
    maps = {
        "mixed": ("blitz", "standard"),
        "all": ("blitz", "standard", "campaign"),
    }.get(preset, (preset,))
    if len(maps) == 1:
        return preset, seed % 2
    return maps[(seed - 1) % len(maps)], (seed // len(maps)) % 2


def observation_bytes(n_actions: int, *, critic: bool = True) -> int:
    return 4 * (GRID_SIZE + GLOBAL_DIM + (CRITIC_DIM if critic else 0) + n_actions * (ACTION_DIM + COORD_DIM))


def unpack_smoke_options(data: memoryview, n_actions: int) -> np.ndarray:
    """Check the optional order statuses without retaining the entire observation frame."""
    if n_actions <= 0 or len(data) != n_actions:
        raise ValueError("Expected one smoke option per action from Godot")
    options = np.frombuffer(data, dtype=np.uint8).copy()
    if (options > 2).any() or not (options == 0).any():
        raise ValueError("Invalid smoke options from Godot")
    return options


def unpack_observation(data: memoryview, n_actions: int, *, critic: bool = True) -> tuple:
    """Decode the tensor layout shared by BC, worker responses and live inference."""
    if n_actions <= 0 or len(data) != observation_bytes(n_actions, critic=critic):
        raise ValueError(f"Invalid observation size {len(data)} for {n_actions} actions")

    offset = 0

    def read(count, dtype="<f4"):
        nonlocal offset
        values = np.frombuffer(data, dtype=dtype, count=count, offset=offset).copy()
        offset += values.nbytes
        return values

    grid = read(GRID_SIZE).reshape(GRID_C, GRID_H, GRID_W)
    global_vec = read(GLOBAL_DIM)
    critic_vec = read(CRITIC_DIM) if critic else None
    features = read(n_actions * ACTION_DIM).reshape(n_actions, ACTION_DIM)
    coords = read(n_actions * COORD_DIM, "<i4").reshape(n_actions, COORD_DIM)
    return grid, global_vec, critic_vec, features, coords


def _bc_records(data: memoryview, source: str) -> Iterator[BCRecord]:
    if len(data) < 4:
        raise ValueError(f"{source}: truncated step count")
    (n_steps,) = struct.unpack_from("<i", data)
    if n_steps < 0:
        raise ValueError(f"{source}: negative step count")
    off = 4
    for step in range(n_steps):
        if off + _RECORD.size > len(data):
            raise ValueError(f"{source}: truncated header for step {step}")
        n_act, chosen, player, expert, outcome = _RECORD.unpack_from(data, off)
        if not 0 <= chosen < n_act or player not in (0, 1) or expert not in (0, 1):
            raise ValueError(f"{source}: invalid metadata for step {step}")
        off += _RECORD.size
        end = off + observation_bytes(n_act)
        if end > len(data):
            raise ValueError(f"{source}: truncated observation for step {step}")
        yield BCRecord(n_act, chosen, player, expert, outcome, *unpack_observation(data[off:end], n_act))
        off = end
    if off != len(data):
        raise ValueError(f"{source}: unexpected data after {n_steps} steps")


def iter_bc_file(path: str) -> Iterator[BCRecord]:
    """Stream a complete gzip-chunked .jmbin shard, requiring the writer's zero terminator."""
    with open(path, "rb") as f:
        header = f.read(32)
        if len(header) != 32:
            raise ValueError(f"{path}: truncated BC header")
        if header[:4] != MAGIC_BC:
            raise ValueError(f"Invalid BC file magic in {path}: {header[:4]!r}")
        schema = struct.unpack_from("<7i", header, 4)
        if schema != _SCHEMA:
            raise ValueError(f"Schema mismatch in {path}: {schema}")

        size = os.fstat(f.fileno()).st_size
        index = 0
        while True:
            raw_len = f.read(4)
            if len(raw_len) != 4:
                raise ValueError(f"{path}: truncated length or missing end marker after {index} chunks")
            (comp_len,) = struct.unpack("<I", raw_len)
            if comp_len == 0:
                if f.read(1):
                    raise ValueError(f"{path}: data after BC end marker")
                return
            index += 1
            source = f"{path} chunk {index}"
            if comp_len > size - f.tell():
                raise ValueError(f"{source}: truncated compressed chunk")
            compressed = f.read(comp_len)
            if len(compressed) != comp_len:
                raise ValueError(f"{source}: truncated compressed chunk")
            try:
                chunk = gzip.decompress(compressed)
            except (OSError, EOFError, zlib.error) as exc:
                raise ValueError(f"{source}: invalid gzip data") from exc
            yield from _bc_records(memoryview(chunk), source)


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _remaining(deadline: float) -> float:
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError("Socket operation exceeded its deadline")
    return remaining


def recv_exact(sock: socket.socket, n: int, deadline: Optional[float] = None) -> bytes:
    buf = bytearray(n)
    mv = memoryview(buf)
    got = 0
    while got < n:
        if deadline is not None:
            sock.settimeout(_remaining(deadline))
        chunk = sock.recv_into(mv[got:], n - got)
        if chunk == 0:
            raise ConnectionError("Peer closed connection")
        got += chunk
    return bytes(buf)


def _drain_output(pipe, marker: bytes, startup_log: bytearray, finished: Event) -> None:
    """Keep draining even after READY. Bound startup diagnostics, including unterminated lines."""
    try:
        with pipe:
            while data := pipe.read(8192):
                if not finished.is_set():
                    startup_log.extend(data)
                    del startup_log[:-16384]
                    if marker in startup_log:
                        finished.set()
    finally:
        finished.set()  # EOF before READY also wakes the constructor.


class GodotEnvWorker:
    """Single headless Godot process serving a Jade Monsoon match over localhost binary TCP."""

    def __init__(self, godot_bin: str, project_dir: str, port: Optional[int] = None,
                 startup_timeout: float = 30.0, rpc_timeout: float = 30.0):
        self.godot_bin = godot_bin
        self.project_dir = os.path.abspath(project_dir)
        self.port = port or _find_free_port()
        self.proc: Optional[subprocess.Popen] = None
        self.sock: Optional[socket.socket] = None
        self.rpc_timeout = rpc_timeout
        self._reader: Optional[Thread] = None
        try:
            self._start(startup_timeout)
        except BaseException:
            self._shutdown(graceful=False)
            raise

    def _start(self, timeout: float) -> None:
        deadline = time.monotonic() + timeout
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
        self.proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        finished = Event()
        log = bytearray()
        marker = f"READY 127.0.0.1:{self.port}".encode()
        reader = Thread(target=_drain_output, args=(self.proc.stdout, marker, log, finished),
                        name=f"godot-output-{self.port}", daemon=True)
        reader.start()
        self._reader = reader
        if not finished.wait(deadline - time.monotonic()):
            raise TimeoutError(f"Godot worker not ready after {timeout}s: {log.decode(errors='replace')}")
        if marker not in log:
            raise RuntimeError(f"Godot worker stopped before READY: {log.decode(errors='replace')}")

        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock.settimeout(_remaining(deadline))
        self.sock.connect(("127.0.0.1", self.port))
        self.num_decks = self.info(deadline=deadline)["num_decks"]

    def _rpc(self, payload: bytes, *, deadline: Optional[float] = None) -> bytes:
        if self.sock is None:
            raise ConnectionError("Godot worker is closed")
        # A stream of partial reads must not restart the timeout for each packet.
        end = time.monotonic() + self.rpc_timeout
        if deadline is not None:
            end = min(deadline, end)
        try:
            self.sock.settimeout(_remaining(end))
            self.sock.sendall(struct.pack("<I", len(payload)) + payload)
            (length,) = struct.unpack("<I", recv_exact(self.sock, 4, end))
            if not 0 < length <= MAX_FRAME_BYTES:
                raise ValueError(f"Invalid Godot worker frame length: {length}")
            return recv_exact(self.sock, length, end)
        except (OSError, ValueError):
            # A partial response cannot be used as the next command's header.
            self._shutdown(graceful=False)
            raise

    def info(self, *, deadline: Optional[float] = None) -> dict:
        raw = self._rpc(struct.pack("<B", CMD_INFO), deadline=deadline)
        if len(raw) != 32:
            raise ValueError(f"Invalid Godot worker info length: {len(raw)}")
        *schema, ndecks = struct.unpack("<8i", raw)
        if tuple(schema) != _SCHEMA or ndecks <= 0:
            raise ValueError(f"Incompatible Godot worker info: {schema}, decks={ndecks}")
        keys = ("version", "grid_c", "grid_h", "grid_w", "global_dim", "critic_dim", "action_dim")
        return dict(zip(keys, schema), num_decks=ndecks)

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
            REQUEST_SMOKE_OPTIONS | int(include_critic),
        )
        return self._unpack_step(self._rpc(payload), f"reset seed={seed}, decks={deck0}/{deck1}", smoke_options=True)

    def step(self, action_idx: int, include_critic: bool = True) -> StepObs:
        payload = struct.pack("<BiB", CMD_STEP, int(action_idx), REQUEST_SMOKE_OPTIONS | int(include_critic))
        return self._unpack_step(self._rpc(payload), f"step action={action_idx}", smoke_options=True)

    @staticmethod
    def _unpack_step(raw: bytes, operation: str = "step", *, smoke_options: bool = False) -> StepObs:
        if len(raw) < _STEP.size:
            raise ValueError("Truncated worker step header")
        done, player, winner, rnd, vp0, vp1, hq0, hq1, n_act, ok = _STEP.unpack_from(raw)
        if not ok:
            raise WorkerStepError(f"Godot worker rejected {operation} (round {rnd}, step_ok=false)")
        obs = StepObs(bool(done), player, winner, rnd, vp0, vp1, hq0, hq1, n_act, True)
        if done:
            if n_act != 0 or len(raw) != _STEP.size:
                raise ValueError("Invalid terminal worker step")
        else:
            data = memoryview(raw)[_STEP.size:]
            if smoke_options:
                size = observation_bytes(n_act)
                obs.smoke_options = unpack_smoke_options(data[size:], n_act)
                data = data[:size]
            obs.grid, obs.global_vec, obs.critic_vec, obs.action_feats, obs.action_coords = unpack_observation(data, n_act)
        return obs

    def close(self) -> None:
        try:
            if self.sock is not None:
                with suppress(OSError, ValueError):
                    self._rpc(bytes([CMD_QUIT]), deadline=time.monotonic() + 0.5)
        finally:
            self._shutdown(graceful=True)

    def _shutdown(self, *, graceful: bool) -> None:
        if self.sock is not None:
            with suppress(OSError):
                self.sock.close()
            self.sock = None
        proc, self.proc = self.proc, None
        if proc is None:
            return
        try:
            proc.wait(timeout=3.0 if graceful else 0.0)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()  # Reap the child even on failed startup or a hung RPC.
        if self._reader is not None:
            self._reader.join(timeout=1.0)
            self._reader = None
        if proc.stdout is not None:
            proc.stdout.close()


class ParallelGodotEnv:
    """Runs N headless Godot workers in parallel for batched RL rollouts and fast evaluation."""

    def __init__(self, n_workers: int, godot_bin: str, project_dir: str):
        self.n_workers = n_workers
        self.pool = ThreadPoolExecutor(max_workers=n_workers)
        futures = []
        try:
            for _ in range(n_workers):
                futures.append(self.pool.submit(GodotEnvWorker, godot_bin, project_dir))
            self.workers: List[GodotEnvWorker] = [f.result() for f in futures]
            self.num_decks = self.workers[0].num_decks
        except BaseException:
            # Other constructors may still complete after the first failure.
            self.pool.shutdown(wait=True, cancel_futures=True)
            with ExitStack() as cleanup:
                for future in futures:
                    if not future.cancelled() and future.exception() is None:
                        cleanup.callback(future.result().close)
            raise

    def reset_many(self, specs: List[Tuple[int, str, int, int, int, bool]]) -> List[StepObs]:
        futs = [
            self.pool.submit(w.reset, seed, preset, d0, d1, opp, crit)
            for w, (seed, preset, d0, d1, opp, crit) in zip(self.workers, specs)
        ]
        return [f.result() for f in futs]

    def step_many(self, indices: List[int], actions: List[int], include_critic: bool = True) -> List[StepObs]:
        futs = [
            self.pool.submit(self.workers[idx].step, act, include_critic)
            for idx, act in zip(indices, actions)
        ]
        return [f.result() for f in futs]

    def close(self) -> None:
        # Let in-flight RPCs finish before sending QUIT on the same sockets.
        self.pool.shutdown(wait=True, cancel_futures=True)
        with ExitStack() as cleanup:
            for worker in self.workers:
                cleanup.callback(worker.close)
            self.workers.clear()
