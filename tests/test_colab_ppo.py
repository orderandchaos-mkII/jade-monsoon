"""Offline checks for Colab command construction. No training or evaluation jobs run."""

from contextlib import redirect_stdout
from io import StringIO
import os
from pathlib import Path
import runpy
import shlex
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, mock_open, patch

from ml import colab_run_ppo as ppo


class ColabTests(unittest.TestCase):
    def test_setup_imports_clean_bundle_before_selftest(self):
        torch = SimpleNamespace(__version__="test", cuda=SimpleNamespace(is_available=lambda: False))
        with patch.dict("sys.modules", torch=torch), patch("builtins.open", mock_open()), \
             patch("os.listdir", return_value=["Godot_v4.8-stable_linux.x86_64"]), patch("os.makedirs"), \
             patch("os.path.exists", return_value=True), patch("subprocess.run") as run, redirect_stdout(StringIO()):
            run.return_value = Mock(returncode=0, stdout="=== SELFTEST PASSED ===")
            runpy.run_path(str(Path(ppo.__file__).with_name("colab_setup.py")))
            setup, test = [call.args[0] for call in run.call_args_list[-2:]]
            self.assertIn("--import", setup)
            self.assertIn("--mode=selftest", test)

    def test_preview_all_presets(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(ppo, "training_lock") as lock:
            for name, updates in (("refined", 8), ("detached", 20), ("round2", 12), ("selfplay", 12)):
                with patch("os.cpu_count", return_value=8), redirect_stdout(StringIO()) as output:
                    ppo.main([name, "--dry-run"])
                self.assertIn(f"--updates {updates}", output.getvalue())
                self.assertIn("--preset all", output.getvalue())
                self.assertIn("--eval-mode all", output.getvalue())
                self.assertEqual(output.getvalue().count("eval_arena.py"), 3 if name == "detached" else 0)
            lock.assert_not_called()

    def test_round2_scaling_and_overrides(self):
        with patch.dict(os.environ, {}, clear=True):
            commands, snapshot = ppo.build_plan("round2", 4, "godot")
            flags = dict(zip(commands[0][3::2], commands[0][4::2]))
            self.assertEqual([flags[k] for k in ("--workers", "--updates", "--steps-per-update")], ["8", "7", "4096"])
            self.assertEqual(snapshot.name, "ppo_init.pt")
            os.environ.update(JM_UPDATES="9", JM_STEPS="2000", JM_INIT_CKPT="prior.pt", JM_LR="1e-5")
            args = ppo.build_plan("round2", 4, "godot")[0][0]
            flags = dict(zip(args[3::2], args[4::2]))
            self.assertEqual([flags[k] for k in ("--eval-every", "--steps-per-update", "--init-ckpt", "--lr")],
                             ["3", "2000", "prior.pt", "1e-5"])

    @unittest.skipUnless(os.name == "posix", "Colab uses POSIX file locks")
    def test_detached_lock_and_stale_pid(self):
        with tempfile.TemporaryDirectory() as d, patch.object(ppo, "PID", Path(d) / "pid"), \
             patch.object(ppo, "LOG", Path(d) / "log"), patch("subprocess.Popen") as popen, \
             patch("os.kill") as kill, redirect_stdout(StringIO()):
            ppo.PID.write_text("12345")
            popen.return_value.pid = 67890
            commands, _ = ppo.build_plan("detached", 4, "/path with space/godot")
            with ppo.training_lock() as pid:
                with self.assertRaises(SystemExit), ppo.training_lock():
                    self.fail("Second launch acquired the active trainer's lock")
                ppo.run_detached(commands, pid)
                self.assertEqual(popen.call_args.kwargs["pass_fds"], (pid.fileno(),))
            kill.assert_not_called()
            self.assertEqual(ppo.PID.read_text(), "67890")
            self.assertTrue(popen.call_args.kwargs["start_new_session"])
            self.assertEqual([shlex.split(line) for line in popen.call_args.args[0][-1].splitlines()], commands)

    def _commands(self, script, available):
        with patch("builtins.open", mock_open(read_data="godot")), patch("os.path.isfile", side_effect=available.__contains__), \
             patch("os.path.exists", return_value=False), patch("os.makedirs"), patch("filecmp.cmp", return_value=False), \
             patch("subprocess.Popen") as popen, patch("subprocess.run"), redirect_stdout(StringIO()):
            popen.return_value.stdout = []
            popen.return_value.wait.return_value = 0
            runpy.run_path(str(Path(ppo.__file__).with_name(script)))
            return [c.args[0] for c in popen.call_args_list]

    def test_uploaded_and_generated_checkpoints(self):
        for root in ("/content", "/content/checkpoints"):
            teacher = root + "/ppo_best.pt"
            bc = root + "/bc_best.pt"
            with patch.object(Path, "is_file", lambda path: str(path) in (teacher, bc)):
                self.assertIn(bc, ppo.build_plan("refined", 4, "godot")[0][0])
                self.assertEqual(ppo.build_plan("selfplay", 4, "godot")[0][0].count(teacher), 2)
            self.assertIn(teacher, self._commands("colab_run_distill.py", {teacher})[0])
            evals = self._commands("colab_run_eval.py", {teacher, bc})
            self.assertEqual(len(evals), 6)
            self.assertIn("campaign", evals[2])
            self.assertIn(teacher, evals[0])
            self.assertIn(bc, evals[-1])
