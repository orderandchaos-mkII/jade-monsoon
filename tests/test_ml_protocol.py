"""Offline wire and lifecycle tests. Only NumPy and the Python standard library are needed."""

from contextlib import redirect_stdout
import gzip
from io import BytesIO, StringIO
import itertools
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import Mock, patch

from ml import inference_server, protocol


SCHEMA = (2, 42, 11, 16, 64, 40, 68)
HEADER = struct.pack("<4s7i", b"JMBC", *SCHEMA)
INFO = struct.pack("<8i", *SCHEMA, 14)


def frame(data):
    return struct.pack("<I", len(data)) + data


def tensors(critic=True):
    grid = bytes(42 * 11 * 16 * 4)
    glob = struct.pack("<64f", *range(64))
    privileged = struct.pack("<40f", *range(40)) if critic else b""
    actions = struct.pack("<136f", *range(136))
    coords = struct.pack("<8i", -1, -1, 3, 4, 0, 1, 2, 3)
    return grid + glob + privileged + actions + coords


class DatasetTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "sample.jmbin"
        self.chunk = struct.pack("<5if", 1, 2, 1, 0, 1, 0.5) + tensors()

    def read(self, data):
        self.path.write_bytes(data)
        return list(protocol.iter_bc_file(self.path))

    def test_complete_shard_and_live_layout(self):
        shard = HEADER + frame(gzip.compress(self.chunk)) * 2 + frame(b"")
        first, second = self.read(shard)
        self.assertEqual((first.n_actions, first.chosen_idx, second.outcome), (2, 1, 0.5))
        self.assertEqual(first.grid.shape, (42, 11, 16))
        self.assertEqual(first.critic_vec[-1], 39)
        self.assertEqual(first.global_vec[-1], 63)
        self.assertEqual(first.action_feats[1, -1], 135)
        self.assertEqual(first.action_coords[0].tolist(), [-1, -1, 3, 4])
        _, _, critic, features, coords = protocol.unpack_observation(memoryview(tensors(False)), 2, critic=False)
        self.assertIsNone(critic)
        self.assertTrue((features == first.action_feats).all())
        self.assertTrue((coords == first.action_coords).all())

    def test_incomplete_and_malformed_shards(self):
        game = frame(gzip.compress(self.chunk))
        for bad in (HEADER[:20], HEADER, HEADER + game[:2], HEADER + game[:-1],
                    HEADER + game, HEADER + game + b"\0", HEADER + frame(b"") + b"garbage",
                    HEADER + frame(b"bad gzip") + frame(b"")):
            with self.subTest(size=len(bad)), self.assertRaisesRegex(ValueError, "sample.jmbin"):
                self.read(bad)
        for bad in (self.chunk[:3], self.chunk[:10], self.chunk[:-1], self.chunk + b"x",
                    struct.pack("<i", -1), struct.pack("<5if", 1, 2, 2, 0, 1, 0.5) + tensors()):
            with self.subTest(size=len(bad)), self.assertRaisesRegex(ValueError, "chunk 1"):
                self.read(HEADER + frame(gzip.compress(bad)) + frame(b""))


class WorkerTests(unittest.TestCase):
    def setUp(self):
        self.client, self.peer = socket.socketpair()
        self.addCleanup(self.client.close)
        self.addCleanup(self.peer.close)

    def launch(self, code, *, startup_timeout=2.0, rpc_timeout=0.15):
        """Exercise a real child and pipe, with an already-connected local socket pair."""
        popen = subprocess.Popen

        def start(cmd, **kwargs):
            self.child = popen([sys.executable, "-B", "-c", code], **kwargs)
            self.addCleanup(self.stop_child, self.child)
            return self.child

        transport = Mock(wraps=self.client)
        transport.connect.return_value = None
        transport.setsockopt.return_value = None
        with patch.object(protocol.subprocess, "Popen", start), patch.object(protocol.socket, "socket", return_value=transport):
            worker = protocol.GodotEnvWorker("stub", ".", port=2222, startup_timeout=startup_timeout, rpc_timeout=rpc_timeout)
        self.addCleanup(worker.close)
        return worker

    @staticmethod
    def stop_child(child):
        if child.poll() is None:
            child.kill()
        child.wait()

    def assert_reaped(self):
        # Looking at returncode instead of poll() checks that the worker itself waited.
        self.assertIsNotNone(self.child.returncode)
        self.assertTrue(self.child.stdout.closed)

    def test_silent_startup_and_stalled_handshake(self):
        for line in ("partial", "READY 127.0.0.1:2222\n"):
            with self.subTest(line=line):
                started = time.monotonic()
                with self.assertRaises(TimeoutError):
                    self.launch(f"import time; print({line!r}, end='', flush=True); time.sleep(4)",
                                startup_timeout=0.3, rpc_timeout=3.0)
                self.assertLess(time.monotonic() - started, 2.0)
                self.assert_reaped()

    def test_early_exit_preserves_diagnostic(self):
        with self.assertRaisesRegex(RuntimeError, "missing scene"):
            self.launch("print('missing scene')")
        self.assert_reaped()

    def test_output_drains_and_unanswered_quit_is_bounded(self):
        self.peer.sendall(frame(INFO))
        worker = self.launch("print('READY 127.0.0.1:2222', flush=True); print('x' * 1048576)")
        self.assertEqual(worker.num_decks, 14)
        self.child.wait(timeout=2)
        worker.close()
        self.assert_reaped()
        self.assertEqual(self.client.fileno(), -1)

    def test_partial_reply_timeout_discards_stream_and_reaps_worker(self):
        self.peer.sendall(frame(INFO) + struct.pack("<I", 34) + b"x")
        worker = self.launch("import time; print('READY 127.0.0.1:2222', flush=True); time.sleep(4)")
        with self.assertRaises(TimeoutError):
            worker.step(0)
        self.assert_reaped()
        with self.assertRaises(ConnectionError):
            worker.step(0)

    def test_partial_reads_share_one_deadline(self):
        sock = Mock()
        sock.recv_into.return_value = 1
        with patch.object(protocol.time, "monotonic", side_effect=[0.0, 0.4, 0.8, 1.2]):
            with self.assertRaises(TimeoutError):
                protocol.recv_exact(sock, 4, deadline=1.0)
        self.assertEqual(sock.recv_into.call_count, 3)
        self.assertAlmostEqual(sock.settimeout.call_args.args[0], 0.2)

    def test_rejected_actions_and_terminal_steps(self):
        with patch.object(protocol.GodotEnvWorker, "_start"):
            worker = protocol.GodotEnvWorker("stub", ".", port=2222)
        rejected = struct.pack("<B5i2fiB", 1, -1, -1, 2, 0, 0, 1.0, 1.0, 0, 0)
        with patch.object(worker, "_rpc", return_value=rejected):
            with self.assertRaisesRegex(protocol.WorkerStepError, "reset seed=42"):
                worker.reset(42)
            with self.assertRaisesRegex(protocol.WorkerStepError, "step action=9"):
                worker.step(9)
        self.assertTrue(worker._unpack_step(rejected[:-1] + b"\1").done)
        live = struct.pack("<B5i2fiB", 0, 1, -1, 2, 0, 0, 1.0, 1.0, 2, 1) + tensors()
        self.assertEqual(worker._unpack_step(live).action_feats.shape, (2, 68))
        with patch.object(worker, "_rpc", return_value=live + bytes([2, 0])) as rpc:
            self.assertEqual(worker.step(0, include_critic=False).smoke_options.tolist(), [2, 0])
            self.assertEqual(rpc.call_args.args[0][-1], 2)
            self.assertEqual(worker.reset(42).smoke_options.tolist(), [2, 0])
            self.assertEqual(rpc.call_args.args[0][-1], 3)
        for suffix in (b"", bytes([0]), bytes([1, 2]), bytes([3, 0])):
            with self.assertRaisesRegex(ValueError, "smoke option"):
                worker._unpack_step(live + suffix, smoke_options=True)
        with self.assertRaises(ValueError):
            worker._unpack_step(live[:-1])

    def test_partial_pool_startup_closes_every_success(self):
        ready = threading.Barrier(3, timeout=3)
        ids = itertools.count()
        workers = [Mock(), Mock()]

        def launch(*args):
            index = next(ids)
            ready.wait()
            if index == 0:
                raise RuntimeError("startup failed")
            time.sleep(0.02)
            return workers[index - 1]

        with patch.object(protocol, "GodotEnvWorker", launch), self.assertRaisesRegex(RuntimeError, "startup failed"):
            protocol.ParallelGodotEnv(3, "stub", ".")
        for worker in workers:
            worker.close.assert_called_once_with()


class InferenceTests(unittest.TestCase):
    def test_disconnects_do_not_poison_later_requests(self):
        request = frame(struct.pack("<ii", SCHEMA[0], 2) + tensors(critic=False))
        reply = struct.pack("<Iif", 8, 1, 0.75)

        def serve(data, *, broken=False):
            conn = Mock(family=socket.AF_INET)
            stream = BytesIO(data)
            conn.recv_into.side_effect = lambda dest, count: stream.readinto(dest)
            if broken:
                conn.sendall.side_effect = BrokenPipeError()
            with redirect_stdout(StringIO()):
                inference_server.handle_client(conn, None, None, 0)
            return conn.sendall

        with patch.object(inference_server, "_predict", return_value=(1, 0.75)) as predict:
            for invalid in (request[:2], request[:7], request[:-1], struct.pack("<I", 0xFFFFFFFF),
                            frame(struct.pack("<ii", 1, 2) + tensors(critic=False)),
                            frame(request[4:] + bytes([1])),
                            frame(request[4:] + bytes([2, 3])),
                            frame(request[4:] + bytes([2, 1])),
                            frame(request[4:] + bytes([2, 0]))[:-1],
                            frame(struct.pack("<ii", SCHEMA[0], -1)), frame(struct.pack("<ii", SCHEMA[0], 1) + b"x")):
                serve(invalid).assert_not_called()
            predict.assert_not_called()
            serve(request, broken=True).assert_called_once_with(reply)
            good = serve(request * 2)
            self.assertEqual([call.args[0] for call in good.call_args_list], [reply, reply])
            self.assertEqual(predict.call_args.args[-2:], (tensors(critic=False), 2))
            serve(frame(request[4:] + bytes([2, 0])) + request)
            self.assertEqual(predict.call_args_list[-2].kwargs["smoke"].tolist(), [2, 0])
            self.assertIsNone(predict.call_args.kwargs["smoke"])


if __name__ == "__main__":
    unittest.main()
