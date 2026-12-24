# Jade Monsoon — Neural AI Training & Desktop Inference

End-to-end training pipeline for **Jade Monsoon** (`JadeMonsoonTeacher`, ~2.67M params) built on top of the authoritative headless Godot 4.8 rules engine ([MatchEngine.gd](../src/core/MatchEngine.gd), [CombatResolver.gd](../src/core/CombatResolver.gd), [FogOfWar.gd](../src/core/FogOfWar.gd)).

## Architecture

1. **Shared Engine Contract (Desktop Teacher & Future Browser Student)**
   - [src/ai/ActionEnumerator.gd](../src/ai/ActionEnumerator.gd): Enumerates 100% legal Fog-of-War-compliant actions across `initiative_bid`, `action`, `combat_order`, and `combat_priority`, and emits a fixed 68-dim candidate-action feature vector + canonical grid coordinates.
   - [src/ai/ObservationBuilder.gd](../src/ai/ObservationBuilder.gd): Builds a canonicalized `42 × 11 × 16` hex-grid tensor (using an exact 180° odd-r hex isomorphism for Player 1 so own HQ is always on the left), a 64-dim global/combat vector, and a 40-dim privileged critic vector (training only, zeroed at inference).
   - [tools/ml_worker.gd](../tools/ml_worker.gd): Headless Godot worker supporting `--mode=selftest`, `--mode=dump_bc` (gzip binary shards), and `--mode=server` (localhost binary TCP RL env).

2. **Desktop Teacher (`ml/model.py`)**
   - `JadeMonsoonTeacher` (2.67M params): 5-block Squeeze-Excitation Hex-Grid ResNet + spatial-gather source/target hex embeddings + 1-layer Candidate-Action Transformer + dual observable/privileged value heads.
   - `JadeMonsoonStudent` (~120K params) + [distill_student.py](distill_student.py): Ready for distilling the desktop teacher into a compact pure-GDScript WebAssembly model later.

## Playing Against the Trained Neural AI (Desktop)

1. Start the local desktop inference server (uses Apple Silicon MPS / CUDA / CPU, ~5 ms/turn):
   ```bash
   ml/.venv/bin/python ml/inference_server.py --ckpt ml/checkpoints/ppo_best.pt
   ```
2. Launch Jade Monsoon on Desktop (`godot --path .`) and start any **Solo Skirmish** match.
   - [NetworkManager.gd](../src/net/NetworkManager.gd) automatically detects the local server on `127.0.0.1:5577` (labeling the opponent `NEURAL AI — ...`) and falls back cleanly to `SkirmishAI` if the server isn't running (and on WebAssembly).

## Re-Training / Continuing PPO on Google Colab

1. **Generate Behavior Cloning shards locally across CPU cores:**
   ```bash
   ml/.venv/bin/python ml/generate_bc_data.py \
     --godot /Applications/Godot.app/Contents/MacOS/Godot \
     --project . --out-dir ml/data/bc_shards --workers 10 --total-games 500 --preset mixed
   ```
2. **Provision Colab GPU & upload bundle:**
   ```bash
   ml/.venv/bin/colab new -s jade-monsoon-rl --gpu T4
   ml/.venv/bin/colab upload -s jade-monsoon-rl /tmp/jm_bundle.tar.gz /content/jm_bundle.tar.gz
   ml/.venv/bin/colab exec -s jade-monsoon-rl --timeout 300 -f ml/colab_setup.py
   ```
3. **Train Stage 1 BC → Stage 2 Asymmetric PPO → Evaluate:**
   - Stage 1 BC: `ml/.venv/bin/colab exec -s jade-monsoon-rl --timeout 1800 -f ml/colab_run_bc.py`
   - Stage 2 PPO: `ml/.venv/bin/colab exec -s jade-monsoon-rl --timeout 1800 -f ml/colab_run_ppo.py`
   - Final 14-Deck Arena Eval: `ml/.venv/bin/colab exec -s jade-monsoon-rl --timeout 900 -f ml/colab_run_eval.py`
   - Download & stop VM:
     ```bash
     ml/.venv/bin/colab download -s jade-monsoon-rl /content/checkpoints/ppo_best.pt ml/checkpoints/ppo_best.pt
     ml/.venv/bin/colab stop -s jade-monsoon-rl
     ```

## Built-In Zero-Dependency Pure-GDScript Student (Desktop & WebAssembly)

A distilled **104,706-parameter** student ([data/neural_student.jmnet](../data/neural_student.jmnet), **205 KB** int16 binary) is bundled directly inside the game and evaluated in pure GDScript by [src/ai/DistilledNeuralAI.gd](../src/ai/DistilledNeuralAI.gd) (**~14.9 ms/turn**, zero Python/GDExtension/thread dependencies — works natively on both Desktop and WebAssembly `docs/play/`).

- **Distillation retention:** `77.5%` Top-1 / `94.2%` Top-3 teacher agreement (`val_mse = 0.048`)
- **Strength vs. `SkirmishAI`:** `58.9% (+63 Elo)` on Blitz (56g) and `57.1% (+50 Elo)` on Standard (28g)
- **Head-to-head vs. 2.67M Teacher (Blitz, 28g):** `17/28 (60.7%, +76 Elo)`

In [NetworkManager.gd](../src/net/NetworkManager.gd), Solo Skirmish automatically selects:
1. Local Desktop Teacher server (`127.0.0.1:5577`, `NEURAL AI [PRO]`) if running
2. Built-in pure-GDScript student (`res://data/neural_student.jmnet`, `NEURAL AI`) on Desktop & WebAssembly
3. Heuristic `SkirmishAI` fallback

To re-distill from a new Teacher checkpoint on Colab:
```bash
ml/.venv/bin/colab exec -s jade-monsoon-distill --timeout 1800 -f ml/colab_run_distill.py
```
