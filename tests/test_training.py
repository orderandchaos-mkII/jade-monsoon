"""Deterministic rollout and evaluation checks. No model weights or live workers."""

from concurrent.futures import Future
from contextlib import redirect_stdout
from io import StringIO
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import numpy as np
import torch

from distill_student import collect_teacher_rollouts
import eval_arena
from generate_bc_data import shard_ranges
from model import JadeMonsoonStudent, JadeMonsoonTeacher, select_device
from protocol import ACTION_DIM, COORD_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W
from train_bc import LengthBucketBatchSampler, split_sizes
from train_ppo import _minibatches, _potential, _rollout_layout


def observation(actions):
    grid = np.zeros((GRID_C, GRID_H, GRID_W), dtype=np.float32)
    grid[0, 0, 0] = 1.0
    return SimpleNamespace(
        done=False, n_actions=actions, grid=grid, global_vec=np.zeros(GLOBAL_DIM, dtype=np.float32),
        action_feats=np.zeros((actions, ACTION_DIM), dtype=np.float32),
        action_coords=np.full((actions, COORD_DIM), -1, dtype=np.int32),
    )


class DeviceTests(unittest.TestCase):
    def test_unusable_metal_falls_back_to_cpu(self):
        with patch("torch.cuda.is_available", return_value=False), patch("torch.backends.mps.is_available", return_value=True):
            with patch("torch.ones", side_effect=RuntimeError("shader mismatch")):
                with self.assertWarnsRegex(RuntimeWarning, "Using CPU"):
                    self.assertEqual(select_device().type, "cpu")
            with patch("torch.ones") as probe:
                self.assertEqual(select_device("cpu").type, "cpu")
                probe.assert_not_called()
                self.assertEqual(select_device().type, "mps")


class DatasetTests(unittest.TestCase):
    def test_mixed_shard_offsets(self):
        self.assertEqual(shard_ranges(3, 8), [(0, 1), (1, 1), (2, 1)])
        self.assertEqual(shard_ranges(8, 3), [(0, 3), (3, 3), (6, 2)])

    def test_small_bc_and_distillation_splits(self):
        for count in (0, 1):
            with self.assertRaises(ValueError):
                split_sizes(count)
        for count in (2, 7, 257, 2049, 30000):
            train, val = split_sizes(count)
            self.assertGreater(min(train, val), 0)
            self.assertEqual(train + val, count)
            sampler = LengthBucketBatchSampler(list(range(train)), batch_size=256)
            batches = list(sampler)
            self.assertEqual(len(batches), len(sampler))
            self.assertCountEqual([i for batch in batches for i in batch], range(train))

    def test_collection_respects_requested_count_below_worker_count(self):
        env = Mock(num_decks=14, n_workers=3)
        env.reset_many.return_value = [observation(2), observation(3), observation(4)]
        teacher = Mock(return_value={"logits": torch.zeros(2, 3), "v_obs": torch.zeros(2)})
        with redirect_stdout(StringIO()):
            samples = collect_teacher_rollouts(teacher, env, torch.device("cpu"), target_steps=2)
        self.assertEqual(len(samples), 2)
        self.assertEqual([len(row) for row in samples.t_logits], [2, 3])
        env.step_many.assert_not_called()


class RolloutTests(unittest.TestCase):
    def test_mixed_seat_rotation(self):
        for preset in ("mixed", "blitz", "standard"):
            maps = ("blitz", "standard") if preset == "mixed" else (preset,)
            expected = [(name, seat) for name in maps for seat in (0, 1)]
            for start in range(4):
                actual = [_rollout_layout(preset, start + i) for i in range(len(expected))]
                self.assertCountEqual(actual, expected)

    def test_minibatches_cover_every_transition(self):
        for count in (1, 7, 8, 9, 19):
            batches = _minibatches(np.arange(count) * 10, 8)
            self.assertCountEqual(np.concatenate(batches), range(count))
            self.assertTrue(all(0 < len(batch) <= 8 for batch in batches))

    def test_victory_point_shaping_uses_normalized_observation(self):
        for seat in (0, 1):
            obs = SimpleNamespace(
                player_idx=seat, hq0_hp=1.0, hq1_hp=1.0, global_vec=np.zeros(64), critic_vec=np.zeros(40),
            )
            for target in (10, 14, 16):
                obs.global_vec[7] = 4.0 / target
                self.assertAlmostEqual(_potential(obs, seat), 0.4 / target)
                self.assertAlmostEqual(_potential(obs, 1 - seat), -0.4 / target)


class ArenaTests(unittest.TestCase):
    def test_teacher_and_student_share_observable_inputs(self):
        with torch.random.fork_rng(devices=[]):
            torch.manual_seed(7)
            for model in (JadeMonsoonTeacher(board_channels=8, num_res_blocks=0, hidden_dim=8),
                          JadeMonsoonStudent(hidden_dim=8)):
                choices, values = eval_arena.batch_infer_actions(
                    model.eval(), [observation(2), observation(3)], torch.device("cpu"),
                )
                self.assertTrue(choices[0] in range(2) and choices[1] in range(3))
                self.assertTrue(np.isfinite(values).all())

    @staticmethod
    def _submit(fn, *args):
        result = Future()
        result.set_result(fn(*args))
        return result

    def setUp(self):
        self.worker = Mock()
        self.env = SimpleNamespace(
            num_decks=14, n_workers=2, workers=[self.worker] * 2, pool=SimpleNamespace(submit=self._submit),
        )

    def test_terminal_resets_drain_queue_and_report_stalls(self):
        self.worker.reset.side_effect = [
            SimpleNamespace(done=True, winner=winner, round_num=18) for winner in (-1, 1, 0, 1, 0, 1)
        ]
        result = eval_arena.eval_vs_skirmish(Mock(), self.env, None, num_pairs=3)
        self.assertEqual((result["wins"], result["games"], result["stuck"]), (5, 5, 1))
        self.assertEqual(self.worker.reset.call_count, 6)
        with self.assertRaisesRegex(RuntimeError, "5/6 games completed, 1 stuck"):
            eval_arena.require_complete_eval(result, 3)

    def test_head_to_head_resets_and_mirrored_seats(self):
        first, second = Mock(), Mock()
        done = SimpleNamespace(done=True, winner=0, round_num=12)
        start = SimpleNamespace(done=False, player_idx=0)
        self.worker.reset.side_effect = [done, done, start, start]
        self.env.step_many = Mock(return_value=[done, done])

        def infer(model, observations, _device, _temperature):
            return [1 if model is first else 2] * len(observations), []

        with patch.object(eval_arena, "batch_infer_actions", side_effect=infer):
            result = eval_arena.eval_model_vs_model(first, second, self.env, None, num_pairs=2)
        eval_arena.require_complete_eval(result, 2)
        self.assertEqual(result["wins"], 2)
        self.env.step_many.assert_called_once_with([0, 1], [1, 2], include_critic=False)
        a, b = [call.args for call in self.worker.reset.call_args_list[-2:]]
        self.assertEqual(a, (b[0], b[1], b[3], b[2], 0, False))
