"""Build a temporary test pack for the production WebAssembly engine.

The release template does not accept a scene override. Give only the test
project a different main scene, and keep all test data outside the live site.
"""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]


def build(samples: Path, output: Path) -> None:
    godot = os.environ.get("GODOT_BIN", "godot")
    with TemporaryDirectory() as tmp:
        project = Path(tmp)
        for folder in ("src", "data", "shaders", "assets/fonts"):
            shutil.copytree(ROOT / folder, project / folder)
        for file in ("icon.svg", "icon.svg.import", "tools/web_shell.html"):
            (project / file).parent.mkdir(exist_ok=True)
            shutil.copy2(ROOT / file, project / file)
        shutil.copy2(samples, project / "decisions.bin")
        shutil.copy2(ROOT / "tests/web_student.gd", project / "web_student.gd")
        (project / "probe.tscn").write_text(
            '[gd_scene load_steps=2 format=3]\n[ext_resource path="res://web_student.gd" type="Script" id="1"]\n'
            '[node name="Probe" type="Node"]\nscript = ExtResource("1")\n'
        )
        settings = (ROOT / "project.godot").read_text().replace("res://scenes/Main.tscn", "res://probe.tscn")
        (project / "project.godot").write_text(settings)
        presets = (ROOT / "export_presets.cfg").read_text().replace('include_filter="', 'include_filter="decisions.bin,')
        (project / "export_presets.cfg").write_text(presets)
        for flags in (["--import"], ["--export-pack", "Web", str(output.resolve())]):
            subprocess.run([godot, "--headless", "--path", tmp, *flags], check=True)
        pack = output.read_bytes()
        if not samples.stat().st_size or samples.read_bytes() not in pack or (ROOT / "data/neural_student.jmnet").read_bytes() not in pack:
            raise ValueError("Missing decision samples or weights in test pack")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    build(args.samples, args.output)
