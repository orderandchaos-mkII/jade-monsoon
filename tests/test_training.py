"""Rollout and evaluation checks. Set GODOT_BIN to include the embedded opponents."""

from collections import Counter
from concurrent.futures import Future
from contextlib import redirect_stdout
from io import StringIO
import os
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import numpy as np
import torch

from check_student import compare
from distill_student import collect_teacher_rollouts, epoch_paths, initial_student
import eval_arena
import inference_server
import train_ppo
from generate_bc_data import shard_ranges
from model import JadeMonsoonStudent, JadeMonsoonTeacher, range_features, select_device, with_order_priors, with_range_priors
from protocol import (ACTION_DIM, COORD_DIM, CRITIC_DIM, GLOBAL_DIM, GRID_C, GRID_H, GRID_W, PROTOCOL_VERSION,
                      GodotEnvWorker, WorkerStepError, rollout_layout)
from student_weights import export_jmnet
from train_bc import LengthBucketBatchSampler, split_sizes
from train_ppo import _minibatches, _potential, _batch_policy_step, _evaluation_policy, _set_critic_warmup


def observation(actions):
    grid = np.zeros((GRID_C, GRID_H, GRID_W), dtype=np.float32)
    grid[0, 0, 0] = 1.0
    return SimpleNamespace(
        done=False, n_actions=actions, grid=grid, global_vec=np.zeros(GLOBAL_DIM, dtype=np.float32),
        critic_vec=np.zeros(CRITIC_DIM, dtype=np.float32),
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
    def test_distillation_keeps_only_selected_epochs_alongside_the_best_student(self):
        out = Path("runs/warm.pt")
        self.assertEqual(epoch_paths(out, [], 5), {})
        self.assertEqual(epoch_paths(out, [2, 5], 5),
                         {2: Path("runs/warm_epoch_002.pt"), 5: Path("runs/warm_epoch_005.pt")})
        for invalid in [0, -1, 6]:
            with self.assertRaisesRegex(ValueError, "saved epoch"):
                epoch_paths(out, [invalid], 5)

    def test_distillation_resumes_both_student_formats_at_their_original_width(self):
        device = torch.device("cpu")
        student = initial_student(device, None, 16)
        with TemporaryDirectory() as tmp:
            checkpoint = str(Path(tmp) / "student.pt")
            weights = str(Path(tmp) / "student.jmnet")
            torch.save({"protocol_version": PROTOCOL_VERSION, "hidden_dim": 16,
                        "model_state": student.state_dict()}, checkpoint)
            export_jmnet(student, weights)
            for path in (checkpoint, weights):
                loaded = initial_student(device, path)
                self.assertEqual(loaded.hidden_dim, 16)
                for key, value in student.state_dict().items():
                    torch.testing.assert_close(loaded.state_dict()[key], value, rtol=0, atol=1e-5)

    def test_distillation_rejects_teacher_as_student(self):
        teacher = JadeMonsoonTeacher(board_channels=8, num_res_blocks=0, hidden_dim=16)
        with patch("distill_student.load_policy", return_value=teacher):
            with self.assertRaisesRegex(ValueError, "student checkpoint"):
                initial_student(torch.device("cpu"), "teacher.pt")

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

    def test_distillation_preserves_the_artillery_shot_with_finite_targets(self):
        env = Mock(num_decks=14, n_workers=1)
        obs = observation(2)
        obs.smoke_options = np.array([2, 0], dtype=np.uint8)
        env.reset_many.return_value = [obs]
        teacher = Mock(return_value={"logits": torch.tensor([[30., 1.]]), "v_obs": torch.zeros(1)})
        with redirect_stdout(StringIO()):
            samples = collect_teacher_rollouts(teacher, env, torch.device("cpu"), target_steps=1)
        self.assertTrue(np.isfinite(samples.t_logits[0]).all())
        self.assertEqual(samples.t_logits[0].argmax(), 1)


class RolloutTests(unittest.TestCase):
    @unittest.skipUnless(os.environ.get("GODOT_BIN"), "Requires a headless Godot project")
    def test_train_from_export_against_the_bundled_opponent(self):
        root = Path(__file__).resolve().parents[1]
        bundled = root / "data/neural_student.jmnet"
        with TemporaryDirectory() as folder, torch.random.fork_rng(devices=[]):
            args = ["train_ppo.py", "--init-ckpt", str(bundled), "--out-dir", folder, "--project", str(root),
                    "--godot", os.environ["GODOT_BIN"], "--preset", "blitz", "--workers", "1", "--device", "cpu",
                    "--updates", "1", "--steps-per-update", "1", "--ppo-epochs", "1", "--critic-warmup", "0",
                    "--selfplay-frac", "0", "--league-frac", "0", "--solo-frac", "1",
                    "--eval-mode", "blitz", "--eval-pairs", "1", "--eval-every", "1", "--keep-evals"]
            with patch("sys.argv", args), redirect_stdout(StringIO()) as log:
                train_ppo.main()
            self.assertRegex(log.getvalue(), r"strategist=[01]/1")
            cpu = torch.device("cpu")
            source = eval_arena.load_policy(str(bundled), cpu)
            initial = eval_arena.load_policy(str(Path(folder) / "student_000.pt"), cpu)
            updated = eval_arena.load_policy(str(Path(folder) / "student_001.pt"), cpu)
            torch.testing.assert_close(source.state_dict(), initial.state_dict(), atol=0., rtol=0.)
            self.assertFalse(torch.equal(initial.head_fc1.weight, updated.head_fc1.weight))

    def test_local_server_uses_the_same_greedy_and_sampled_shot_check(self):
        obs = observation(4)
        raw = b"".join(x.tobytes() for x in (obs.grid, obs.global_vec, obs.action_feats, obs.action_coords))
        smoke = np.array([2, 1, 0, 0], dtype=np.uint8)
        model = Mock(return_value={"logits": torch.tensor([[40., 20., 15., -3.]]), "v_obs": torch.zeros(1)})
        predict = inference_server._predict
        cpu = torch.device("cpu")
        self.assertEqual(predict(model, cpu, 0., raw, 4), (0, 0.))
        self.assertEqual(predict(model, cpu, 0., raw, 4, smoke=smoke), (2, 0.))
        self.assertEqual(predict(model, cpu, .001, raw, 4, smoke=smoke), (1, 0.))

    def test_smoke_preserves_shots_in_rollout_update_and_greedy_arena(self):
        # Shell costing a shot, shell without a shot, smoke card, pass.
        obs = observation(4)
        obs.smoke_options = np.array([2, 1, 0, 0], dtype=np.uint8)
        logits = torch.tensor([[40., 20., 15., -3.]])
        player = Mock(return_value={"logits": logits, "v_obs": torch.zeros(1)})
        cpu = torch.device("cpu")
        self.assertEqual(eval_arena.batch_infer_actions(player, [obs], cpu)[0], [2])
        self.assertTrue(player.call_args.args[4].all(), "Network must still see every legal action")
        action, logp, _ = _batch_policy_step(player, [obs], cpu)
        self.assertNotEqual(action, [0])
        step = train_ppo.Transition(obs.grid, obs.global_vec, obs.critic_vec, obs.action_feats,
                                    obs.action_coords, action[0], logp[0], 0., smoke_options=obs.smoke_options)
        batch = train_ppo._collate_transitions([step], cpu)
        scores = eval_arena.order_logits(logits, batch["smoke_options"])
        self.assertEqual(scores.argmax(1).item(), 1)
        self.assertAlmostEqual(torch.log_softmax(scores, 1)[0, action[0]].item(), logp[0], places=5)
        self.assertEqual(logits[0, 0], 40.)
        obs.smoke_options[0] = 1
        self.assertEqual(eval_arena.batch_infer_actions(player, [obs], cpu)[0], [0])

    @unittest.skipUnless(os.environ.get("GODOT_BIN"), "Requires a headless Godot project")
    def test_native_opponents_play_only_the_other_seat_and_reset(self):
        worker = GodotEnvWorker(os.environ["GODOT_BIN"], str(Path(__file__).resolve().parents[1]))
        self.addCleanup(worker.close)
        for mode in (-1, 9):
            with self.assertRaises(WorkerStepError):
                worker.reset(73, opp_mode=mode)
        for mode in (3, 6, 7, 4, 5, 8, 1, 2):
            obs = worker.reset(73, opp_mode=mode)
            self.assertFalse(obs.done)
            while not obs.done:
                self.assertEqual(obs.player_idx, 1 - mode % 2)
                self.assertEqual(len(obs.smoke_options), obs.n_actions)
                obs = worker.step(0)
            self.assertIn(obs.winner, (0, 1))
        obs = worker.reset(73, opp_mode=0)
        self.assertEqual(obs.player_idx, 0)
        self.assertEqual(worker.step(0).player_idx, 1)

    def test_solo_opponents_rotate_on_every_map_in_both_seats(self):
        counts = Counter()
        seen = Counter()
        for seed in range(1, 37):
            preset, seat = rollout_layout("all", seed)
            name, mode = train_ppo._solo_match(counts, preset, seat)
            self.assertEqual(mode % 2, 1 - seat)
            self.assertEqual(name, f"{('strategist', 'warden', 'blitz')[(mode - 3) // 2]}_p{seat}")
            seen[preset, mode] += 1
        self.assertEqual(seen, Counter({(p, m): 2 for p in ("blitz", "standard", "campaign") for m in range(3, 9)}))

    def test_solo_training_respects_the_opponent_budget(self):
        for fraction in ("-0.1", "0.31", "nan"):
            args = ["train_ppo.py", "--godot", "unused", "--init-ckpt", "unused",
                    "--selfplay-frac", ".2", "--league-frac", ".5", "--solo-frac", fraction]
            with patch("sys.argv", args), patch("sys.stderr", new=StringIO()), self.assertRaises(SystemExit):
                train_ppo.main()

    def test_ppo_finishes_games_before_changing_opponents_or_evaluating(self):
        # Two league matches need different numbers of actions. The shorter
        # one reaches the batch target before the longer one has finished.
        env = Mock(num_decks=4, n_workers=2)
        remaining = [0, 0]

        def decision(player):
            obs = observation(2)
            obs.player_idx = player
            obs.hq0_hp = obs.hq1_hp = 1
            return obs

        def reset(specs):
            self.assertEqual(remaining, [0, 0])
            remaining[:] = [2, 4]
            return [decision(0) for _ in specs]

        def step(workers, actions, include_critic):
            self.assertEqual(len(workers), len(actions))
            results = []
            for w in workers:
                self.assertGreater(remaining[w], 0)
                remaining[w] -= 1
                results.append(decision(remaining[w] % 2) if remaining[w] else SimpleNamespace(done=True, winner=0))
            return results

        env.reset_many.side_effect = reset
        env.step_many.side_effect = step
        result = {"games": 2, "wins": 1, "stuck": 0, "win_rate": 50.}
        with TemporaryDirectory() as folder, torch.random.fork_rng(devices=[]):
            base, rival = Path(folder) / "base.pt", Path(folder) / "rival.jmnet"
            torch.save({"protocol_version": PROTOCOL_VERSION, "hidden_dim": 8,
                        "model_state": JadeMonsoonStudent(hidden_dim=8).state_dict()}, base)
            export_jmnet(JadeMonsoonStudent(hidden_dim=16), str(rival))
            args = ["train_ppo.py", "--init-ckpt", str(base), "--out-dir", folder, "--godot", "unused",
                    "--workers", "2", "--steps-per-update", "1", "--updates", "2", "--ppo-epochs", "1",
                    "--league-frac", "1", "--selfplay-frac", "0", "--league-rival", str(rival),
                    "--keep-evals", "--eval-every", "1", "--eval-pairs", "1", "--eval-mode", "blitz", "--device", "cpu"]
            with patch("sys.argv", args), patch.object(train_ppo, "ParallelGodotEnv", return_value=env), \
                    patch.object(train_ppo, "eval_vs_skirmish", return_value=result), redirect_stdout(StringIO()), \
                    patch.object(train_ppo, "batch_infer_actions", wraps=eval_arena.batch_infer_actions) as opponent:
                train_ppo.main()
            self.assertEqual(remaining, [0, 0])
            self.assertEqual(env.reset_many.call_count, 2)
            self.assertEqual(env.step_many.call_count, 8)
            self.assertEqual(opponent.call_args.args[0].hidden_dim, 16)
            self.assertTrue((Path(folder) / "student_001.pt").is_file())
            env.close.assert_called_once()

    def test_student_rollout_uses_only_visible_information(self):
        student = JadeMonsoonStudent(hidden_dim=8).eval()
        obs = observation(3)
        with torch.random.fork_rng(devices=[]):
            torch.manual_seed(907)
            expected = _batch_policy_step(student, [obs], torch.device("cpu"))
            obs.critic_vec.fill(np.nan)
            torch.manual_seed(907)
            self.assertEqual(expected, _batch_policy_step(student, [obs], torch.device("cpu")))

    def test_mixed_seat_rotation(self):
        for preset in ("all", "mixed", "blitz", "standard", "campaign"):
            maps = {"mixed": ("blitz", "standard"), "all": ("blitz", "standard", "campaign")}.get(preset, (preset,))
            expected = [(name, seat) for name in maps for seat in (0, 1)]
            for start in range(4):
                actual = [rollout_layout(preset, start + i) for i in range(len(expected))]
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
    def test_parity_checks_all_scores_and_the_exact_choice_even_on_a_near_tie(self):
        student = JadeMonsoonStudent(hidden_dim=8)
        with torch.no_grad():
            for param in student.parameters():
                param.zero_()
        obs = observation(2)
        data = b"".join(x.tobytes() for x in (obs.grid, obs.global_vec, obs.action_feats, obs.action_coords))
        with TemporaryDirectory() as folder, redirect_stdout(StringIO()):
            path = Path(folder) / "sample.bin"
            path.write_bytes(struct.pack("<ifff", 2, 0., 0., 0.) + data)
            compare(student, path)
            for other in (-0.001, 1e-7):
                path.write_bytes(struct.pack("<ifff", 2, 0., 0., other) + data)
                with self.assertRaises(AssertionError):
                    compare(student, path)
        self.assertEqual(next(student.parameters()).dtype, torch.float32)

    def test_short_suites_rotate_opponents_without_skipping_decks(self):
        self.worker.reset.return_value = SimpleNamespace(done=True, winner=0, round_num=10)
        for preset in ("blitz", "standard", "campaign"):
            result = eval_arena.eval_vs_skirmish(Mock(), self.env, None, num_pairs=14, preset=preset)
            for deck in result["deck_stats"].values():
                self.assertEqual((deck["ai_g"], deck["opp_g"]), (2, 2))
        pairs = {tuple(sorted(call.args[2:4])) for call in self.worker.reset.call_args_list}
        self.assertEqual(len(pairs), 42)
        self.assertTrue(all(a != b for a, b in pairs))
        cycle = {(a, b) for _, a, b in eval_arena._pairings(182, 14, False)}
        self.assertEqual(len(cycle), 182)

    def test_student_evaluation_uses_shipped_precision_without_changing_training(self):
        base = JadeMonsoonStudent(hidden_dim=16)
        rng = torch.random.get_rng_state()
        policy = _evaluation_policy(base, torch.device("cpu"))
        torch.testing.assert_close(torch.random.get_rng_state(), rng)
        self.assertFalse(policy.training)
        self.assertTrue(base.training)
        self.assertFalse(torch.equal(policy.act_fc1.weight, base.act_fc1.weight))
        with TemporaryDirectory() as folder:
            weights = Path(folder) / "student.jmnet"
            export_jmnet(base, str(weights))
            expected = eval_arena.load_policy(str(weights), torch.device("cpu"))
            torch.testing.assert_close(policy.state_dict(), expected.state_dict(), rtol=0, atol=0)

    def test_grove_and_facility_priors_exclude_smoke_and_terrain_orders(self):
        student = JadeMonsoonStudent(hidden_dim=16)
        grid = torch.zeros(1, GRID_C, GRID_H, GRID_W)
        grid[0, 0, 1, 1] = grid[0, 13, 1, 1] = 1
        actions = torch.zeros(1, 6, ACTION_DIM)
        for i, verb in enumerate((15, 22, 33, 15, 13, 13)):
            actions[0, i, verb] = 1
        actions[0, 3, 50] = -1  # Indirect-only weapon entering smoke
        actions[0, 5, 50] = 1   # Collector
        coords = torch.full((1, 6, COORD_DIM), -1)
        coords[0, :3, 2:] = 1
        args = (grid, torch.zeros(1, GLOBAL_DIM), actions, coords, torch.ones(1, 6, dtype=torch.bool))
        delta = with_order_priors(student, 0, 1, 1, 0)(*args)["logits"] - student(*args)["logits"]
        torch.testing.assert_close(delta, torch.tensor([[6., 0., 0., 0., -1.5, 0.]]))

    def test_defense_channel_excludes_other_uses_of_feature_66(self):
        base = JadeMonsoonStudent(hidden_dim=16)
        original = with_order_priors(base, 2, 3, 1, .15)
        defended = with_order_priors(base, 2, 3, 1, .15, defense=5)
        self.assertEqual(defended.hidden_dim, original.hidden_dim)
        actions = torch.zeros(1, 6, ACTION_DIM)
        for i, verb in enumerate([11, 12, 13, 16, 1, 11]):
            actions[0, i, verb] = 1
        actions[0, :5, 66] = 1
        inputs = (torch.zeros(1, GRID_C, GRID_H, GRID_W), torch.zeros(1, GLOBAL_DIM), actions,
                  torch.full((1, 6, COORD_DIM), -1), torch.ones(1, 6, dtype=torch.bool))
        delta = defended(*inputs)["logits"] - original(*inputs)["logits"]
        torch.testing.assert_close(delta, torch.tensor([[5., 5., 0., 0., 0., 0.]]))

    def test_teacher_and_student_start_with_the_same_order_scores(self):
        config = dict(board_channels=8, num_res_blocks=0, hidden_dim=16)
        teacher = JadeMonsoonTeacher(**config).eval()
        student = JadeMonsoonStudent(hidden_dim=16).eval()
        grid = torch.zeros(1, GRID_C, GRID_H, GRID_W)
        grid[:, 0] = 1
        grid[0, 13:15, 1, 1] = 1  # Friendly grove
        grid[0, 13, 2, 2] = 1     # Vacant grove
        actions = torch.zeros(1, 4, ACTION_DIM)
        actions[0, 0, 15] = actions[0, 1, 11] = actions[0, 1, 66] = 1
        actions[0, 2, 5] = 1
        coords = torch.full((1, 4, COORD_DIM), -1)
        coords[0, 0] = torch.tensor([1, 1, 2, 2])
        args = (grid, torch.zeros(1, GLOBAL_DIM), actions, coords, torch.tensor([[True, True, True, False]]))
        priors = (2, 3, 1, .15, 4)
        trained = with_order_priors(teacher, *priors)
        scores = trained(*args)
        expected = with_order_priors(student, *priors)(*args)["logits"] - student(*args)["logits"]
        torch.testing.assert_close(scores["logits"] - teacher(*args)["logits"], expected)
        torch.testing.assert_close(scores["v_obs"], teacher(*args)["v_obs"])
        self.assertEqual(scores["logits"][0, -1].item(), -1e9)
        with TemporaryDirectory() as folder:
            checkpoint = Path(folder) / "teacher.pt"
            torch.save({"protocol_version": PROTOCOL_VERSION, "config": dict(config, order_channels=10),
                        "model_state": trained.state_dict()}, checkpoint)
            restored = eval_arena.load_policy(str(checkpoint), torch.device("cpu"))
            torch.testing.assert_close(restored(*args), scores)

    def test_all_matchups_use_both_deck_assignments_and_seats(self):
        self.env.num_decks = 3
        self.worker.reset.return_value = SimpleNamespace(done=True, winner=0, round_num=10)
        result = eval_arena.eval_vs_skirmish(Mock(), self.env, None, num_pairs=6, all_matchups=True)
        eval_arena.require_complete_eval(result, 6)
        self.assertEqual(result["wins"], 6)
        for deck in result["deck_stats"].values():
            self.assertEqual((deck["ai_g"], deck["opp_g"]), (4, 4))
        calls = [call.args for call in self.worker.reset.call_args_list]
        self.assertEqual(len({a[0] for a in calls}), 3)
        self.assertEqual({(a[2], a[3], a[4]) for a in calls},
                         {(a, b, seat) for a in range(3) for b in range(3) if a != b for seat in (1, 2)})
        with self.assertRaises(ValueError):
            list(eval_arena._pairings(2, 3, True))

    def test_reject_previous_observation_layout_even_when_dimensions_match(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "student.pt"
            student = JadeMonsoonStudent(hidden_dim=8)
            checkpoint = {"hidden_dim": 8, "model_state": student.state_dict()}
            torch.save(checkpoint, path)
            with self.assertRaisesRegex(ValueError, "observation version"):
                eval_arena.load_policy(str(path), torch.device("cpu"))
            torch.save(dict(checkpoint, protocol_version=PROTOCOL_VERSION), path)
            restored = eval_arena.load_policy(str(path), torch.device("cpu"))
            quantized = path.with_suffix(".jmnet")
            export_jmnet(restored, str(quantized))
            embedded = eval_arena.load_policy(str(quantized), torch.device("cpu"))
            for left, right in zip(student.parameters(), embedded.parameters()):
                torch.testing.assert_close(left, right, atol=1e-5, rtol=0)
            with quantized.open("r+b") as handle:
                handle.seek(4)
                handle.write((PROTOCOL_VERSION - 1).to_bytes(4, "little"))
            with self.assertRaisesRegex(ValueError, "schema"):
                eval_arena.load_policy(str(quantized), torch.device("cpu"))

    def test_corrupt_student_is_rejected_before_release(self):
        with TemporaryDirectory() as folder:
            weights = Path(folder) / "student.jmnet"
            student = JadeMonsoonStudent(hidden_dim=8)
            export_jmnet(student, str(weights))
            good = weights.read_bytes()
            with torch.no_grad():
                student.head_fc2.bias[0] = float("nan")
            with self.assertRaisesRegex(ValueError, "nonfinite"):
                export_jmnet(student, str(weights))
            self.assertEqual(weights.read_bytes(), good)
            for bad in (good[:4], good[:32], good[:-2], good + b"?"):
                weights.write_bytes(bad)
                with self.assertRaises(ValueError):
                    eval_arena.load_policy(str(weights), torch.device("cpu"))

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

    def test_range_features_use_visible_units_and_changes_in_coverage(self):
        grid = torch.zeros(1, GRID_C, GRID_H, GRID_W)
        grid[:, 0] = 1
        grid[0, 18, 2, 0] = grid[0, 19, 2, 7] = 1  # Friendly and opposing HQ
        grid[0, 28, 2, 3] = 1
        grid[0, 32, 2, 3] = 1 / 3  # Visible enemy with range one
        phase = torch.zeros(1, GLOBAL_DIM)
        phase[0, 1] = 1
        actions = torch.zeros(1, 4, ACTION_DIM)
        actions[0, 0, 15] = actions[0, 1, 15] = 1
        actions[0, 2, 16] = actions[0, 2, 67] = 1
        actions[0, 3, 11] = 1
        actions[0, :, 34] = .5
        actions[0, :, 37] = 2 / 3
        coords = torch.tensor([[[0, 2, 1, 2], [4, 2, 5, 2], [1, 2, 3, 2], [-1, -1, 0, 2]]])
        mask = torch.ones(1, 4, dtype=torch.bool)
        plain = JadeMonsoonStudent(hidden_dim=16)
        student = with_range_priors(plain, [1., 2., 3., 4., 5., 6., 7., 8.])
        inputs = grid, phase, actions, coords, mask
        orig = plain(*inputs)
        scored = student(*inputs)
        torch.testing.assert_close(scored["v_obs"], orig["v_obs"])
        torch.testing.assert_close(scored["logits"] - orig["logits"], torch.tensor([[6., 6., 15., 6.]]))
        scored["logits"].sum().backward()
        torch.testing.assert_close(student.range_weights.grad, torch.tensor([1., 1., 2., 1., 1., 0., 1., 1.]))
        grid[0, 28, 2, 3] = 0
        torch.testing.assert_close(student(*inputs)["logits"] - plain(*inputs)["logits"],
                                   torch.tensor([[0., 3., 8., 0.]]))
        phase.zero_()
        torch.testing.assert_close(student(*inputs), plain(*inputs))

    def test_range_scores_handle_odd_rows_exposure_and_missing_tiles(self):
        # A range-two battery moving from an even row toward an odd row
        # can hit the same target from two tiles. Only one avoids return fire.
        plain = JadeMonsoonStudent(hidden_dim=16)
        student = with_range_priors(plain, [0., 0., 4., 0., 1., 0., 0., 0.])
        grid = torch.zeros(1, GRID_C, GRID_H, GRID_W)
        grid[:, 0] = 1
        grid[0, 18, 1, 0] = grid[0, 19, 1, 8] = 1
        grid[0, 28, 3, 4] = 1
        grid[0, 32, 3, 4] = 1 / 3
        phase = torch.zeros(1, GLOBAL_DIM)
        phase[0, 1] = 1
        actions = torch.zeros(1, 5, ACTION_DIM)
        actions[..., 15] = actions[..., 34] = 1
        actions[..., 37] = 2 / 3
        coords = torch.tensor([[[1, 2, 3, 2], [1, 2, 4, 2], [3, 2, 1, 2],
                                [1, 2, GRID_W, GRID_H], [-1, -1, 3, 2]]])
        inputs = grid, phase, actions, coords, torch.ones(1, 5, dtype=torch.bool)
        def delta():
            return student(*inputs)["logits"] - plain(*inputs)["logits"]

        torch.testing.assert_close(delta(), torch.tensor([[5., 1., -5., 0., 0.]]))
        grid[0, 32, 3, 4] = 2 / 3
        torch.testing.assert_close(delta(), torch.tensor([[1., 1., -1., 0., 0.]]))
        # Smoke blocks a distant direct shot, but adjacent direct fire still
        # works. An indirect-only battery in smoke cannot fire at any range.
        actions[0, :2, 50] = 1
        actions[0, 2, 51] = 1
        torch.testing.assert_close(delta(), torch.tensor([[0., 1., 0., 0., 0.]]))
        actions[0, 1, 50] = -1
        torch.testing.assert_close(delta(), torch.zeros(1, 5))

    def test_response_features_exclude_the_mover_and_respect_smoke_and_fog(self):
        student = JadeMonsoonStudent(hidden_dim=16, use_ranges=True, use_responses=True)
        grid = torch.zeros(1, GRID_C, GRID_H, GRID_W)
        grid[:, 0] = 1
        grid[0, 18, 2, 0] = grid[0, 19, 2, 7] = 1
        grid[0, 13, 2, 4] = grid[0, 15, 2, 4] = 1
        # Our mover at x=1 and a second army at x=3 can both fire on
        # the target at x=4. Moving to x=2 exposes us to return fire.
        grid[0, 27, 2, [1, 3]] = 1
        grid[0, 29, 2, 1] = .5
        grid[0, 29, 2, 3] = .75
        grid[0, 32, 2, 1] = 1
        grid[0, 32, 2, 3] = 1 / 3
        grid[0, 28, 2, 4] = 1
        grid[0, 29, 2, 4] = .75
        grid[0, 31, 2, 4] = .25
        grid[0, 32, 2, 4] = 2 / 3
        phase = torch.zeros(1, GLOBAL_DIM)
        phase[0, 1] = 1
        actions = torch.zeros(1, 5, ACTION_DIM)
        actions[0, :2, 15] = actions[0, 2, 16] = actions[0, 3:, 11] = 1
        actions[0, :, 34] = .5
        actions[0, :, 36] = .25
        actions[0, :, 37] = 1
        actions[0, 1, 50] = -1
        coords = torch.tensor([[[1, 2, 2, 2], [1, 2, 2, 2], [1, 2, 4, 2], [-1, -1, 0, 2], [-1, -1, -1, -1]]])
        with torch.no_grad():
            student.response_weights[1, 7] = 1  # Only count nearby allies.
            student.range_weights.fill_(1)

        def extra():
            return range_features(student.distances, grid, phase, actions, coords, student.response_weights)[0, :, 8:]

        features = extra()
        torch.testing.assert_close(features[0], torch.tensor([.5, 0., 0., 0., 0., 0., 0., 0.]))
        torch.testing.assert_close(features[1], torch.tensor([.5, -.75, -1., -2., 0., 0., 0., 0.]))
        torch.testing.assert_close(features[2], torch.tensor([0., 0., 0., 0., .75, .5625, 0., 0.]))
        self.assertAlmostEqual(features[3, 6].item(), .5)
        torch.testing.assert_close(features[4], torch.zeros(8))
        result = student(grid, phase, actions, coords, torch.ones(1, 5, dtype=torch.bool))
        result["logits"].sum().backward()
        self.assertTrue((student.response_weights.grad.abs().sum(1) > 0).all())
        grid[0, 28, 2, 4] = 0
        torch.testing.assert_close(extra()[:3, :3], torch.zeros(3, 3))
        torch.testing.assert_close(extra()[2], torch.zeros(8))
        phase.zero_()
        torch.testing.assert_close(extra(), torch.zeros(5, 8))

    def test_forecasts_survive_export_and_further_training(self):
        with self.assertRaisesRegex(ValueError, "range"):
            JadeMonsoonStudent(hidden_dim=16, use_responses=True)
        base = JadeMonsoonStudent(hidden_dim=16, use_ranges=True, use_responses=True)
        with torch.no_grad():
            base.range_weights.copy_(torch.arange(16) / 4.)
            base.response_weights.copy_(torch.linspace(-3., 3., 28).reshape(2, 14))
        student = with_order_priors(base, 0., 0., 0., 0.)
        with TemporaryDirectory() as folder:
            for path in (Path(folder) / "response.pt", Path(folder) / "response.jmnet"):
                if path.suffix == ".pt":
                    torch.save(dict(protocol_version=PROTOCOL_VERSION, hidden_dim=student.hidden_dim,
                                    model_state=student.state_dict()), path)
                else:
                    export_jmnet(student, str(path))
                loaded = eval_arena.load_policy(str(path), torch.device("cpu"))
                torch.testing.assert_close(loaded.range_weights, base.range_weights, atol=.0001, rtol=0)
                torch.testing.assert_close(loaded.response_weights, base.response_weights, atol=.0001, rtol=0)
            encoded = path.read_bytes()
            for invalid in (encoded[:-1], encoded[:24] + (5).to_bytes(4, "little") + encoded[28:]):
                path.write_bytes(invalid)
                with self.assertRaises(ValueError):
                    eval_arena.load_policy(str(path), torch.device("cpu"))

    def test_optional_range_weights_round_trip_and_require_a_complete_tensor(self):
        student = with_range_priors(JadeMonsoonStudent(hidden_dim=16), [float(i) for i in range(8)])
        with TemporaryDirectory() as folder:
            path = Path(folder) / "range.jmnet"
            for quantize in (True, False):
                export_jmnet(student, str(path), quantize)
                loaded = eval_arena.load_policy(str(path), torch.device("cpu"))
                torch.testing.assert_close(loaded.range_weights, student.range_weights, atol=.0002, rtol=0)
                data = path.read_bytes()
                for invalid in (data[:-1], data + b"x", data[:24] + (4).to_bytes(4, "little") + data[28:]):
                    path.write_bytes(invalid)
                    with self.assertRaises(ValueError):
                        eval_arena.load_policy(str(path), torch.device("cpu"))
            checkpoint = Path(folder) / "range.pt"
            torch.save(dict(protocol_version=PROTOCOL_VERSION, hidden_dim=16, model_state=student.state_dict()), checkpoint)
            restored = eval_arena.load_policy(str(checkpoint), torch.device("cpu"))
            torch.testing.assert_close(student.range_weights, restored.range_weights)

    def test_student_prior_channels_preserve_the_distilled_policy(self):
        with torch.random.fork_rng(devices=[]):
            torch.manual_seed(77)
            base = JadeMonsoonStudent(hidden_dim=16)
            grid = torch.rand(1, GRID_C, GRID_H, GRID_W)
            grid[:, 0] = 1
            actions = torch.zeros(1, 3, ACTION_DIM)
            actions[0, 0, 0] = actions[0, 1, 0] = 1  # Initiative bids
            actions[0, 1, 67] = .2  # One extra die
            actions[0, 2, 5] = 1  # Pass
            inputs = (grid, torch.rand(1, GLOBAL_DIM), actions,
                      torch.full((1, 3, COORD_DIM), -1), torch.ones(1, 3, dtype=torch.bool))
            outputs = base(*inputs)
            widened = with_order_priors(base, 0, 0, 0, 0)
            torch.testing.assert_close(widened(*inputs), outputs)
            trained = with_order_priors(base, 1, 1.5, .5, .2)
            adjusted = trained(*inputs)
            torch.testing.assert_close(adjusted["v_obs"], outputs["v_obs"])
            torch.testing.assert_close(adjusted["logits"] - outputs["logits"],
                                       torch.tensor([[0., -4.8, -1.]]))
            self.assertTrue(all(p.requires_grad for p in trained.parameters()))

    def test_critic_warmup_cannot_change_cloned_policy(self):
        for model in (JadeMonsoonTeacher(board_channels=8, num_res_blocks=0, hidden_dim=8),
                      JadeMonsoonStudent(hidden_dim=8)):
            _set_critic_warmup(model, True)
            obs = observation(2)
            output = model(
                torch.tensor(obs.grid[None]), torch.tensor(obs.global_vec[None]),
                torch.tensor(obs.action_feats[None]), torch.tensor(obs.action_coords[None]).long(),
                torch.ones(1, 2, dtype=torch.bool), torch.tensor(obs.critic_vec[None]),
            )
            self.assertFalse(output["logits"].requires_grad)
            self.assertTrue(output["v_obs"].requires_grad)
            if isinstance(model, JadeMonsoonTeacher):
                self.assertTrue(output["v_critic"].requires_grad)
            _set_critic_warmup(model, False)
            self.assertTrue(all(p.requires_grad for p in model.parameters()))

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

    def test_arena_requests_the_embedded_rival_in_both_seats(self):
        self.worker.reset.return_value = SimpleNamespace(done=True, winner=1, round_num=9)
        for style, codes in (("strategist", [3, 4]), ("warden", [5, 6]), ("blitz", [7, 8])):
            result = eval_arena.eval_model_vs_model(Mock(), style, self.env, None, num_pairs=1)
            self.assertEqual((result["wins"], result["games"]), (1, 2))
            self.assertEqual([call.args[4] for call in self.worker.reset.call_args_list[-2:]], codes)
        with self.assertRaises(ValueError):
            eval_arena.eval_model_vs_model(Mock(), "unknown", self.env, None, num_pairs=1)
