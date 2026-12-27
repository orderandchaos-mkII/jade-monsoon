# Jade Monsoon AI

**Playing the game needs no Python installation.** In the Solo lobby, choose an engine under **Opponent Wardeck & AI Engine**.

| Engine | Where it runs | How it works |
| --- | --- | --- |
| **Neural AI** (default) | Desktop and web | [Godot inference](../src/ai/DistilledNeuralAI.gd) reads the bundled [quantized student](../data/neural_student.jmnet) offline. |
| **Heuristic AI** | Desktop and web | SkirmishAI applies tactical rules. It also handles decisions when neural inference is unavailable. |
| **Local PyTorch** | Desktop only | [NetworkManager](../src/net/NetworkManager.gd) checks for a teacher on `127.0.0.1:5577` when the match starts. If the server is unavailable, the embedded student takes over. |

## Local setup

Run these commands from the repository root in a POSIX shell with Godot 4.8 on `PATH`. Set `GODOT` to the executable's full path if needed. Reuse an existing virtual environment if you have one.

```sh
GODOT="$(command -v godot)"
python3 -m venv ml/.venv
source ml/.venv/bin/activate
python -m pip install -r ml/requirements.txt
"$GODOT" --headless --path . --import
```

To play against the teacher, supply a trained checkpoint at `ml/checkpoints/ppo_best.pt`, run the server below and select **Local PyTorch** in the game. The server chooses CUDA when available and CPU otherwise. Stop it with Ctrl+C.

```sh
python ml/inference_server.py --ckpt ml/checkpoints/ppo_best.pt
```

## Check the worker and embedded model

[The worker](../tools/ml_worker.gd) runs the game engine headlessly using starter decks and the [simulation roster](../tools/simulation_roster.json). [The observation builder](../src/ai/ObservationBuilder.gd) encodes 42 × 11 × 16 grid values and 64 global features. [The action enumerator](../src/ai/ActionEnumerator.gd) provides 68 features and four coordinates per candidate. The teacher's training critic also receives 40 privileged features. The policy uses the player's view.

```sh
PYTHONPATH=ml python -B -m unittest discover -s tests -p 'test_*.py'
"$GODOT" --headless --path . --script tools/ml_worker.gd -- --mode=selftest --games=14 --preset=blitz
mkdir -p ml/runs
weights="$PWD/data/neural_student.jmnet"
dump="$PWD/ml/runs/student-decision.bin"
"$GODOT" --headless --path . --script tests/test_student_parity.gd -- \
  --weights="$weights" --dump-parity="$dump"
python ml/check_student.py "$dump" --weights "$weights"
```

The Godot test plays a fixed-seed match and saves one decision. [The Python check](check_student.py) loads the same quantized weights and compares every candidate score, the chosen action and the value prediction for that decision.

## Train locally

The BC, PPO and arena commands accept `--device cpu`, `--device mps` or a CUDA device such as `--device cuda:0`. Automatic selection prefers CUDA, then tests Metal tensor operations before using MPS. If the installed PyTorch shaders cannot run, it falls back to CPU.

The [teacher and student](model.py) use the same input layout. [The Python worker pool](protocol.py) launches local Godot processes and communicates over loopback TCP. Training writes to the paths below. Use fresh directories for independent runs so old shards stay separate and earlier checkpoints remain available.

### 1. Generate demonstration games

```sh
python ml/generate_bc_data.py --godot "$GODOT" --project . \
  --out-dir ml/data/bc_shards --workers 8 --total-games 500 --preset mixed
```

Mixed games alternate Blitz and Standard across shard boundaries. The files in `ml/data/bc_shards` are also the input for Colab.

### 2. Train and evaluate the teacher

[Behavior cloning](train_bc.py) learns from the demonstration actions and outcomes. [PPO](train_ppo.py) starts from that checkpoint and combines self-play, historical opponents and SkirmishAI. The [arena](eval_arena.py) plays both seats for each match pair. Pass `--opp-ckpt ml/checkpoints/bc_best.pt` to compare against the earlier policy.

```sh
python ml/train_bc.py --data-glob 'ml/data/bc_shards/shard_*.jmbin' \
  --out ml/checkpoints/bc_best.pt
python ml/train_ppo.py --godot "$GODOT" --project . --workers 4 --preset mixed \
  --init-ckpt ml/checkpoints/bc_best.pt --out-dir ml/checkpoints
python ml/eval_arena.py --godot "$GODOT" --project . --workers 4 \
  --ckpt ml/checkpoints/ppo_best.pt --pairs 14 --preset blitz
```

### 3. Distill and verify a student

```sh
python ml/distill_student.py --godot "$GODOT" --project . --workers 4 \
  --teacher ml/checkpoints/ppo_best.pt --out-pt ml/checkpoints/student_best.pt \
  --out-jmnet ml/checkpoints/neural_student.jmnet
```

[Distillation](distill_student.py) collects teacher predictions, trains the student, exports int16 weights, then benchmarks the PyTorch student against SkirmishAI and the teacher. To verify the exported model, repeat the comparison above with `weights="$PWD/ml/checkpoints/neural_student.jmnet"`. The game continues to load `data/neural_student.jmnet` until you replace it and rebuild the export.

## Train on Colab

The following workflow uses the Colab CLI installed in `ml/.venv`. Generate the demonstration shards locally first. The bundle includes the scripts, game data and fonts used during headless startup. It leaves out the local environment, checkpoints, game art and audio.

```sh
mkdir -p ml/runs ml/checkpoints
COPYFILE_DISABLE=1 tar -czf ml/runs/jm_bundle.tar.gz project.godot icon.svg icon.svg.import \
  src scenes shaders data assets/fonts tools/ml_worker.gd tools/ml_worker.gd.uid \
  tools/simulation_roster.json ml/.gdignore ml/*.py
session=jade-monsoon-rl
colab new -s "$session" --gpu T4
colab upload -s "$session" ml/runs/jm_bundle.tar.gz /content/jm_bundle.tar.gz
colab exec -s "$session" --timeout 600 -f ml/colab_setup.py
python ml/upload_shards.py "$session"
colab exec -s "$session" --timeout 1800 -f ml/colab_run_bc.py
colab exec -s "$session" --timeout 1800 --env JM_PPO_PRESET=refined -f ml/colab_run_ppo.py
```

[Setup](colab_setup.py) extracts the bundle into `/content/jade_monsoon`, imports the Godot project and tests the worker. [The uploader](upload_shards.py) sends local shards to `/content/shard_*.jmbin`. [Behavior cloning](colab_run_bc.py) writes `/content/checkpoints/bc_best.pt`. [The PPO launcher](colab_run_ppo.py) writes `/content/checkpoints/ppo_best.pt`.

### PPO presets

Preview a preset locally with `python ml/colab_run_ppo.py round2 --dry-run`. Select it remotely with `--env JM_PPO_PRESET=round2` in the PPO command.

| Preset | Starting point | Result |
| --- | --- | --- |
| `refined` (default) | BC | Eight foreground updates |
| `detached` | BC | Twenty background updates followed by Blitz and Standard evaluation. Check `/content/ppo_train.log` and `/content/ppo.pid` before starting another stage. |
| `round2` | Previous PPO with BC reference | CPU-scaled updates and a copy of the best model at `/content/ppo_init.pt` |
| `selfplay` | Previous PPO as both starting model and reference | Twelve updates and a copy of the best model at `/content/ppo_best_final.pt` |

Round 2 accepts `JM_UPDATES`, `JM_STEPS`, `JM_LR`, `JM_KL`, `JM_ENT`, `JM_SEED` and `JM_INIT_CKPT` through additional `--env` flags. To resume in a fresh session, upload prior weights to `/content/bc_best.pt` and `/content/ppo_init.pt` after setup. For distillation alone, upload a teacher to `/content/ppo_best.pt`.

### Evaluate, distill and retrieve the models

After training finishes, run [evaluation](colab_run_eval.py) and [distillation](colab_run_distill.py). Both print the selected teacher path. In a session containing uploaded and newly trained weights, check that path before comparing results. Download any additional snapshots you need before stopping the VM.

```sh
colab exec -s "$session" --timeout 900 -f ml/colab_run_eval.py
colab exec -s "$session" --timeout 1800 -f ml/colab_run_distill.py
colab download -s "$session" /content/checkpoints/ppo_best.pt ml/checkpoints/ppo_best.pt
colab download -s "$session" /content/checkpoints/student_best.pt ml/checkpoints/student_best.pt
colab download -s "$session" /content/checkpoints/neural_student.jmnet ml/checkpoints/neural_student.jmnet
colab stop -s "$session"
```
