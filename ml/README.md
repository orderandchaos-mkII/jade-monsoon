# Jade Monsoon AI

**Playing the game needs no Python installation.** In the Solo lobby, choose an engine under **Opponent Wardeck & AI Engine**.

| Engine | Where it runs | How it works |
| --- | --- | --- |
| **Neural AI** (default) | Desktop and web | [Godot inference](../src/ai/DistilledNeuralAI.gd) reads the bundled [quantized student](../data/neural_student.jmnet) offline. |
| **Heuristic AI** | Desktop and web | SkirmishAI applies tactical rules. It also handles decisions when neural inference is unavailable. |
| **Local PyTorch** | Desktop only | [NetworkManager](../src/net/NetworkManager.gd) checks for a local model on `127.0.0.1:5577` when the match starts. If the server is unavailable, Strategist takes over. |

## v0.11.4 Neural opponent

The desktop and WebAssembly builds share a **278,120-byte int16 model** with 138,974 parameters and a hidden width of 152. It estimates incoming fire from visible forces, weighs overlapping firing ranges, and considers how to contest groves while protecting its HQ. It sees the same fog of war and legal orders as the player.

We fitted two attack forecasts on public positions from 504 games, using subsequent enemy attacks as labels. On 2,681 held-out field positions, the mean squared probability error fell from 0.152 for a range-only estimate to 0.124. For HQ attacks the two estimates were close, at 0.040 and 0.039. Predictions affect order scores only. The engine resolves actual attacks.

The 192-wide teacher played 432 games against SkirmishAI, the three v0.11.3 commanders and itself. After pruning the network, we distilled its order rankings and position estimates on 46,405 decisions. The smaller student agreed on 95.4% of 8,959 decisions held out by deal. The release uses this student with eight tactical features and both forecasts embedded in the weights.

### Development games against SkirmishAI

We compared the two exported Strategists under the same rules, with matching maps, decks, seats, seeds and opening hands. The 390 games include 96 games between different starter or playbook decks, 192 between generated decks and 102 with identical lists. The generated lists were separate from training.

| Map | Games | v0.11.3 wins | v0.11.4 wins |
| --- | ---: | ---: | ---: |
| Blitz Delta | 130 | 83 | 86 |
| Monsoon Sector | 130 | 82 | 93 |
| Deep Canopy | 130 | 80 | 86 |
| **All maps** | **390** | **245 (62.8%)** | **265 (67.9%)** |

In seat 1, the usual Solo opponent, wins rose from 116 to 131 of 195. Across both seats, 61 losses became wins and 41 wins became losses. HQ victories rose from 2 to 6 and HQ losses fell from 51 to 33. We used these games to compare candidates. The larger independent benchmark was stopped before release. The older 58.9% result used different rules and matchups.

### Development games against the v0.11.3 commanders

| Opponent | Games | v0.11.3 Strategist wins | v0.11.4 Strategist wins |
| --- | ---: | ---: | ---: |
| Strategist | 96 | 48 | 46 |
| Warden | 96 | 46 | 50 |
| Blitz | 96 | 48 | 55 |
| **All three** | **288** | **142 (49.3%)** | **151 (52.4%)** |

The biggest gain came against Blitz. Resampling whole deck pairs gives a 95% interval of −1.7 to +8.0 percentage points for the overall change. These results leave the relative strength of the two versions uncertain.

## Solo personalities

The three Neural AI opponents share one quantized student, one set of legal orders and the same fog of war. Their differences come from scoring positions. Selecting a style leaves the Wardeck, starting resources and dice alone.

- **Strategist** uses the trained scores unchanged. This is the default and the reference for PyTorch comparisons.
- **Warden** doubles the basic HQ guard bonus when an enemy is visible within three hexes or within that enemy's firing range. Moving off the HQ gives up the same bonus. The separate risk forecast is shared across commanders.
- **Blitz** values closing on the enemy HQ at 2.25 per hex, up to three hexes per move, even for light units. It gives 50% more weight to bringing the HQ into range. Armed deployments and unloads gain 1.5 plus up to three points for forward placement.
- **Random** picks once from those three using a separate generator seeded from the match. Combat and logs keep the choice hidden until the debrief.

### Matched games

In v0.11.3 each pilot faced SkirmishAI with both sides using identical lists. We played [five starters](../data/starter_decks.json) followed by [twelve playbook lists](../tools/playbook.json) on Blitz, Standard and Campaign, switching seats on each deal. With zero-based map and deck indices, the seed was `1806000000 + 100000 * map + 200 * deck`. Each column covers the same 102 games.

| Outcome | Strategist | Warden | Blitz |
| --- | ---: | ---: | ---: |
| Wins | 54 | 60 | 60 |
| Own HQ destroyed | 18 | 11 | 14 |
| Games attacking the enemy HQ by round five | 3 | 3 | 19 |
| Battles at the enemy HQ across all rounds | 21 | 22 | 73 |
| Victories by destroying the enemy HQ | 1 | 1 | 2 |

Blitz put pressure on the HQ much earlier. Grove points still decided most games. One deal per map and deck, played from both seats, gives a useful check on behaviour and limited evidence about relative strength. The [deck league](../README.md#parallel-deck-testing) can run additional mirrored comparisons.

## Alternating orders

Players alternate single orders. The bid winner opens Operations. Two consecutive passes close Operations or Attacks, and the first passer opens the next phase. The heuristic and neural policies both use [the engine’s legal orders](../src/core/OrderOptions.gd). Auto Pass is a local control for human commanders.

Observation version 2 encodes the active order phase, the initiative winner, the opponent’s pass and smoke. The layout changed even though the tensor sizes stayed the same. Generate new demonstration shards and retrain both networks. The worker, inference server and embedded model loader reject incompatible data.

## v0.11.3 mechanics checks

Version 0.11.3 kept the earlier weights and v2 tensor sizes. The inputs distinguish equipment bonuses, reinforcement troops, damage to both sides and supply rewards. The price of a free order is zero. Recovery decisions use the acting player’s discard pile. The opponent’s discard stays private even when a recovery card can search it at resolution.

Both AIs and the player must discover a resource node before building a Collector. Control tests gave Bastion Aurelia one affordable Collector and no other cards on seeds 0–39 for each map. Before the visibility fix, 114 of those 120 openings gave the AIs at least one site hidden from the player. The heuristic chose one in 73 openings and the student in 44. The corrected version offered none. A previously discovered node remains available when sight is lost.

Grid channel 32 represents stationary range under smoke. Channel 35 excludes armies that spent their attack on a smoke shell or cloaking. For moves, deployments and unloads, action slots 50 and 51 describe smoke at the destination and origin. Zero keeps normal reach, +1 allows adjacent direct fire and −1 blocks an indirect-only weapon. Other order types use these slots for their own attributes. Python and Godot apply the same projection. Actual attack orders go through the engine’s line-of-sight and joint return-fire checks.

Regenerate demonstrations before further training. Older v2 shards still load and lack these distinctions. A distinct input lets a new model learn a difference. The current weights may still undervalue that input.

### Mechanics seen in full matches

The two neural seats played 165 self-play games on 330 generated lists, then 108 more on 14 specialist lists selected to exercise infrequent mechanics. Every deck passed the 200-point validator. The same model controlled both seats, with no forced plays.

| Observed at least once | Broad sample | Including specialist decks |
| --- | ---: | ---: |
| Cards played from hand | 325 / 335 | 335 / 335 |
| HQs used at setup | 15 / 15 | 15 / 15 |
| Printed abilities | 52 / 56 | 56 / 56 |
| Resolved effect types | 25 / 26 | 26 / 26 |
| Non-HQ facility types built | 10 / 10 | 10 / 10 |
| AI order categories chosen | 25 / 25 | 25 / 25 |

The 273 games covered 80,208 decisions and 8,605 plays of printed cards. Plays include countered cards. Passive abilities count when their rule or bonus calculation ran. The focused games establish coverage and should be excluded from estimates of normal play frequency. River Landing appeared in 19 games. Combat withdrawal and Tech Cache each appeared in one. The independent [mechanics test](../tests/test_ai_mechanics.gd) exercises all 335 cards even when the model declines to use one.

Only four of these games ended in HQ destruction. In 46 games the AI could smoke its own HQ against a visible ranged threat. It never chose that target, and none of the threatened HQs fell that round. Use aggressive opponents and examples where racing for points wins when training HQ defense. Keep these test deals out of future training data.

## v0.11.2 Solo decks

Desktop and WebAssembly retain the v0.11.1 student. Rarity and collection changes leave the policy inputs and combat stats intact. Two [opponent lists](../data/starter_decks.json) changed. Each gained a second supply card. Verdant Bloom also gained a second Spore-Pod Lobber, and Iron Monsoon a second Sky-Sweeper Flak Tripod. The two free lists keep their original cards.

After selecting the swaps on separate deals, each AI played all ten pairs of presets against itself. Each pairing had 18 seeds per map across three maps, with the seats reversed for every deal. The same seeds starting at `1671300000` were reused with the original lists. Each cell shows wins in 432 games.

| Preset | Neural before | Neural after | Heuristic before | Heuristic after |
| --- | ---: | ---: | ---: | ---: |
| 7th Air-Cav | 258 | 250 | 233 | 207 |
| Brass & Velvet | 213 | 193 | 242 | 223 |
| Verdant Bloom | 186 | 205 | 177 | 223 |
| Iron Monsoon | 169 | 199 | 175 | 211 |
| Delta Coalition | 254 | 233 | 253 | 216 |

In a separate Solo check on Monsoon Sector, SkirmishAI piloted the free list against the Neural opponent. These are wins by the free list in the usual player seat on 128 deals per row. The seeds start at `1672700000` and cycle through the four rows in order. The test also reversed the seats, keeping each AI on its assigned deck.

| Free list | Neural opponent | Before | After | After, reversed |
| --- | --- | ---: | ---: | ---: |
| 7th Air-Cav | Verdant Bloom | 70 | 58 | 45 |
| 7th Air-Cav | Iron Monsoon | 58 | 43 | 53 |
| Brass & Velvet | Verdant Bloom | 65 | 54 | 51 |
| Brass & Velvet | Iron Monsoon | 54 | 45 | 40 |

For the default pairing and usual seat, Air-Cav won 45.3% against Verdant Bloom. Iron was harder for both lists. These figures measure a specific AI matchup. Human results may differ.

## v0.11.1 model

Desktop and WebAssembly use the same 302,904-byte int16 student with 151,370 parameters. The model keeps the eight range coefficients and the artillery smoke check. It uses the existing observation format and legal orders.

We continued from the full precision parent of the previous student. Three PPO training runs covered 191,424 decisions in 1,218 games. Between the first two runs, we added 22 features derived from the player’s view and fitted 39 coefficients using paired game outcomes. The later runs included 330 generated decks and six supply-heavy lists. The learner played all 15 HQs and selected all 335 hand cards at least once. Some expensive cards saw only a few plays.

We froze the selected weights before scoring the final benchmark. Each of the 741 pairs among 39 decks played on three maps with both seats and deck assignments swapped. Ten decks were reserved for testing. The heuristic comparisons used identical deals under the v0.11.0 rules.

| Map | Games per comparison | Previous vs heuristic | New vs heuristic | New vs previous |
| --- | ---: | ---: | ---: | ---: |
| Blitz Delta | 2,964 | 1,674 | 1,762 | 1,627 |
| Monsoon Sector | 2,964 | 1,610 | 1,734 | 1,639 |
| Deep Canopy | 2,964 | 1,619 | 1,740 | 1,653 |
| **All maps** | **8,892** | **4,903 (55.1%)** | **5,236 (58.9%)** | **4,919 (55.3%)** |

The paired gain against SkirmishAI was 3.74 percentage points (95% interval 2.8 to 4.7). The direct win rate had a 95% interval of 54.6% to 56.0%. We resampled intact deck pairs 20,000 times within matchup groups. Against the heuristic, point wins rose from 4,455 to 4,923. The new model destroyed 170 enemy HQs, down from 303. It lost its own HQ 1,039 times, up from 848.

The standard Godot and PyTorch comparison passed. Across 12 additional games, browser and desktop scores matched exactly on 44,806 legal actions. Two scores differed from the higher-precision PyTorch reference beyond the usual tolerance. Replaying the four-wide sums in Godot’s order reproduced both scores exactly. All 1,778 top choices agreed.

## v0.10.3 decisions

Desktop and WebAssembly use the same weights as v0.10.2. The embedded AI now checks its highest-ranked order before firing an artillery smoke shell. If that battery can already hit a visible enemy player’s force, the AI takes its highest-ranked order outside artillery smoke. Smoke cards remain available. This preserves the option to fire during Attacks. The check uses the player's view of the board and leaves the model scores unchanged.

SkirmishAI buys at most one initiative die from its largest surplus. For each resource it keeps enough for the cards in hand, with a minimum reserve of two. When choosing between fallback deployment hexes it tries the forward hex first from either side of the map.

### Match results

Both neural policies faced the updated SkirmishAI on identical deals. Each of 91 deck pairs played four games per map, covering both decks in both seats. The [game records](https://github.com/orderandchaos-mkII/jade-monsoon/releases/download/v0.10.3/benchmarks.json) also include results against the earlier heuristic, a separate bidding test and a direct comparison between neural policies.

| Map | Previous neural wins | Updated neural wins | Updated win rate (95% interval) |
| --- | ---: | ---: | ---: |
| Blitz Delta | 237/364 | 253/364 | 69.5% (65.1–73.9%) |
| Monsoon Sector | 193/364 | 207/364 | 56.9% (52.5–61.3%) |
| Deep Canopy | 187/364 | 198/364 | 54.4% (49.7–59.1%) |
| **All maps** | **617/1,092** | **658/1,092** | **60.3% (57.4–63.1%)** |

The updated neural AI turned 57 losses into wins and lost 16 games it previously won. The paired gain was 3.8 percentage points (95% interval +2.0 to +5.6). Intervals use 20,000 bootstrap samples of whole deck pairs with all seats and maps kept together. Against the previous neural policy it won 592 of 1,092 games (54.2%). The base seeds were `94260217` against SkirmishAI and `95476152` for the direct comparison.

In the default solo matchup, Verdant Bloom faced a heuristic playing 7th Air-Cav on Monsoon Sector. On 128 fresh seeds, Verdant Bloom won 62 games with the updated neural AI, 51 with the previous neural policy and 52 with the updated heuristic. Results depend on the decks and map. These tests measure AI play only.

Across 12 more games, WebAssembly and desktop Godot returned identical scores for all 32,453 candidates. Both agreed with PyTorch on the highest scoring order for all 1,547 decisions before the smoke check. A separate end-to-end comparison on all three maps matched all 919 game steps across desktop and web, including eight changes to the model's first choice under the new smoke check.

## v0.10.2 model

The embedded model runs on desktop and WebAssembly. It has 118,414 parameters and occupies 236,992 bytes as scaled int16 weights. It estimates how moving, deploying or unloading changes firing opportunities and coverage near HQ, using the armies the player can see. It still chooses from the game's legal orders.

### Training and selection

We continued training the original distilled student with PPO. The first run used seed `16273`, order priors `2 3 1 0.15` and defense prior `4`. Starting from update 8, we added the eight range coefficients described below and trained with seed `43721` against self-play, past snapshots, SkirmishAI and the frozen v0.10.1 model. The selected checkpoint was update 8 of this second run. Those two stages contributed 127,821 training decisions from 911 games.

We also distilled 61,440 predictions from the updated teacher on a Colab T4. Epoch 8 agreed with 80.9% of the teacher's moves on the validation split. We selected the game model by playing matches. On the same 168 development games against each opponent, the new distillation won 104 against SkirmishAI and 82 against the previous student. The range-aware student won 111 and 91 respectively. We froze its exported bytes before evaluating the release.

### Release evaluation

The [game-by-game results](https://github.com/orderandchaos-mkII/jade-monsoon/releases/download/v0.10.2/benchmarks.json) include the model hashes, map, seed, decks, seats, rounds and victory conditions. The two models faced SkirmishAI on the same seeds starting at `7429000`. The direct comparison used base seed `8531000`. Each test covered all 91 deck pairs on each map with seats and deck assignments reversed. The 95% intervals use 20,000 bootstrap draws of whole deck pairs, keeping maps and seats together.

| Map | v0.10.1 wins vs heuristic | v0.10.2 wins vs heuristic | v0.10.2 win rate (95% interval) | v0.10.2 wins vs v0.10.1 |
| --- | ---: | ---: | ---: | ---: |
| Blitz Delta | 249/364 | 265/364 | 72.8% (68.7–76.9%) | 174/364 |
| Monsoon Sector | 219/364 | 226/364 | 62.1% (58.0–66.2%) | 184/364 |
| Deep Canopy | 216/364 | 222/364 | 61.0% (56.0–65.9%) | 188/364 |
| **All maps** | **684/1,092** | **713/1,092** | **65.3% (62.5–68.2%)** | **546/1,092** |

The new model beat SkirmishAI on every map. Most of the 29 additional wins came in seat 0. In seat 1, the usual solo opponent, wins increased from 354 to 356 of 546. The paired overall gain was 2.7 percentage points (95% interval −0.1 to +5.4), so an improvement over the previous model remains uncertain.

Against SkirmishAI, the new model won 679 games on points, 18 by destroying HQs and 16 at the round limit. HQ losses fell from 152 to 104. The two neural models tied 546–546 head to head. The new one won more often by HQ destruction (56–4), while the previous one won more often on points (532–482).

In a separate 64-seed check of the default solo setup, the opponent played Verdant Bloom against 7th Air-Cav on Monsoon Sector. The new model won 28 games, the previous model won 21 and SkirmishAI won 24. The new model lost its HQ seven times, down from 16 with the previous model.

Across 12 more games, desktop Godot and the browser build returned identical scores for all 35,295 candidates. Both chose the same actions as PyTorch on 1,532 decisions. The maximum difference in action probability between the embedded model and float32 PyTorch was 0.0000063.

## v0.10.0 and v0.10.1 model

These releases used the same 236,968-byte int16 student with 118,406 parameters on desktop and web. All decisions use the current player's legal choices and visible board. The desktop server's value estimate is uncalibrated and diagnostic only.

The 2,666,275-parameter teacher learned from 123,510 decisions in 504 matches on Blitz and Standard. We generated demonstrations with six workers, `--preset mixed --seed 40620 --eps 0.04`. Teacher training on a Colab T4 used `--seed 1427 --epochs 14 --batch-size 192 --lr 0.0007`. The best imitation checkpoint agreed with 79.5% of validation moves. We evaluated reinforcement updates against the same 84-game suite on all three maps. The starting teacher stayed ahead with 47 wins, so it supplied the targets for distillation.

The 128-wide student trained locally on 120,000 teacher decisions from self-play and games against SkirmishAI on all three maps. It reached 78.3% agreement on 9,600 validation decisions and won 40 of 84 development games against SkirmishAI. We then compared strategic starting weights and trained a student with PPO for 24 updates. We selected the export by match wins.

| Candidate | 168 development games | 84 development games | 252 games in Godot |
| --- | ---: | ---: | ---: |
| Distilled with order priors `1 1.5 0.5 0.2` | 107 | 44 | 143 |
| Same student after six PPO updates | 97 | 52 | 146 |
| **Released student with order priors `2 3 1 0.15`** | **108** | **50** | **153** |

The selected policy gives more weight to saving bid resources and holding groves. Those preferences are encoded in the trained network's extra channels. They require no runtime scripts beyond the regular student scorer. To reproduce the release from the original `distilled.pt` checkpoint, run the following from the repository root.

```sh
PYTHONPATH=ml python - <<'PY'
import torch
from eval_arena import load_policy
from model import with_order_priors
from student_weights import export_jmnet

base = load_policy("ml/checkpoints/alternating/distilled.pt", torch.device("cpu"))
model = with_order_priors(base, 2, 3, 1, 0.15)
export_jmnet(model, "ml/checkpoints/alternating/release.jmnet")
PY
git show v0.10.0:data/neural_student.jmnet | cmp ml/checkpoints/alternating/release.jmnet -
```

The repository includes the exported weights. Training checkpoints stay local.

### Release evaluation

The exported student played 1,092 fresh games against the updated SkirmishAI in headless Godot. All games finished without fallback. We tested all 91 pairs of the 14 decks on each map, swapping both seat and deck on the same seed. Seat 1 is the default solo opponent.

| Map | Seat 0 wins | Seat 1 wins | Total wins | Win rate | 95% interval |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blitz Delta | 116/182 | 124/182 | 240/364 | 65.93% | 61.81–70.05% |
| Monsoon Sector | 99/182 | 107/182 | 206/364 | 56.59% | 51.65–61.54% |
| Deep Canopy | 107/182 | 95/182 | 202/364 | 55.49% | 50.55–60.44% |
| **All maps** | **322/546** | **326/546** | **648/1,092** | **59.34%** | **56.78–62.00%** |

The student won 636 games on points, four by destroying an HQ and eight at the round limit. The heuristic destroyed the student's HQ in 171 games. Results varied by deck, from 31/78 with Verdant Bloom to 60/78 with Freelance Monsoon.

We used base seed `4203000` and calculated percentile intervals by resampling the 91 deck pairs 20,000 times. Each resample kept both seats, deck assignments and maps together. The [release benchmarks](https://github.com/orderandchaos-mkII/jade-monsoon/releases/download/v0.10.0/benchmarks.json) include each game and a separate comparison with the previous model on seed range `5106000`. The previous model from `c1d6f38` used its original scorer with the new observations and rules. Some inputs changed meaning since it was trained.

In a separate browser test, WebAssembly and desktop Godot produced identical float32 scores for 109 candidate actions and five position evaluations. Both picked the same five actions as PyTorch.

## Local setup

Run these commands from the repository root in a POSIX shell with Godot 4.8 on `PATH`. Set `GODOT` to the executable's full path if needed. Reuse an existing virtual environment if you have one.

```sh
GODOT="$(command -v godot)"
python3 -m venv ml/.venv
source ml/.venv/bin/activate
python -m pip install -r ml/requirements.txt
"$GODOT" --headless --path . --import
```

To play against a teacher or student, pass its checkpoint to the server and select **Local PyTorch** in the game. The server chooses CUDA when available and CPU otherwise. Stop it with Ctrl+C. The desktop client includes a battery's visible-shot status when a smoke order would cost it a shot. Restart older servers with the current script to use that check.

```sh
python ml/inference_server.py --ckpt ml/checkpoints/alternating/ppo_best.pt
# Or replay the embedded Strategist's greedy policy through PyTorch
python ml/inference_server.py --ckpt data/neural_student.jmnet --temp 0
```

For deterministic play with the round two teacher, use `--ckpt ml/checkpoints/round2/teacher_012.pt --temp 0` if you have that local checkpoint. The earlier `round2/teacher.pt` supplied the second distillation run. These teachers won 101 and 99 of the 168 development games against SkirmishAI respectively. The repository only ships the compact student.

While the server runs, start `godot --headless --path . --script tests/test_neural_client.gd` in a second terminal to play a full Blitz match through the desktop client.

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
"$GODOT" --headless --path . --script tests/test_ai_mechanics.gd -- \
  --weights="$weights" --dump-parity="$PWD/ml/runs/mechanics.bin"
cat ml/runs/mechanics.bin >> "$dump"
python ml/check_student.py "$dump" --weights "$weights"
```

The Godot test plays a fixed-seed match and saves the first nontrivial decision in each phase. It also samples a later move with an enemy in sight when available. Godot multiplies four rows at a time with `Vector4` and `Projection`, so its rounding order differs from PyTorch's. [The Python check](check_student.py) loads the same quantized weights and checks every score against a reference that accumulates the linear layers in double precision. It also compares action probabilities with the float32 model. Both PyTorch runs must agree with Godot on the value estimate and pick exactly the same action.

The second dump adds legal positions for every hand card, both combat roles, custom HQ locations and smoke. Set `weights` to a candidate export to test that same model in both dumps without replacing the bundled student. Add `--details` to the mechanics command for the IDs chosen freely, tested separately and used as HQs. A card offered in isolation can still be passed over in normal play.

To check WebAssembly, [build and serve the site](../README.md#build-the-website) and run the commands below with Playwright and Chromium installed. The first page loads an isolated test pack into the site's WebAssembly engine. It replays the native decisions above, checks the scores, move and position value, then closes. The remaining browser tests load the actual game. The test pack stays outside the published site.

```sh
pack="$PWD/ml/runs/web-parity.pck"
python tests/build_parity_pack.py "$dump" "$pack"
JADE_PARITY_PACK="$pack" node tests/check_web.cjs
```

## Train locally

The BC, PPO and arena commands accept `--device cpu`, `--device mps` or a CUDA device such as `--device cuda:0`. Automatic selection prefers CUDA, then tests Metal tensor operations before using MPS. If the installed PyTorch shaders cannot run, it falls back to CPU.

The [teacher and student](model.py) use the same input layout. [The Python worker pool](protocol.py) launches local Godot processes and communicates over loopback TCP. Training writes to the paths below. Use fresh directories for independent runs so old shards stay separate and earlier checkpoints remain available.

### 1. Generate demonstration games

```sh
python ml/generate_bc_data.py --godot "$GODOT" --project . \
  --out-dir ml/data/bc_shards --workers 6 --total-games 504 --preset all
```

Use `--preset all` for Blitz, Standard and Campaign in rotation across shard boundaries. The `mixed` preset rotates through Blitz and Standard. The files in `ml/data/bc_shards` are also the input for Colab.

### 2. Train and evaluate the teacher

[Behavior cloning](train_bc.py) learns from the demonstration actions and outcomes. [PPO](train_ppo.py) starts from that checkpoint and combines self-play, historical opponents and SkirmishAI. The [arena](eval_arena.py) plays both seats for each match pair. Pass `--opp-ckpt ml/checkpoints/alternating/bc_best.pt` to compare against the earlier policy.

```sh
mkdir -p ml/checkpoints/alternating
python ml/train_bc.py --data-glob 'ml/data/bc_shards/shard_*.jmbin' \
  --out ml/checkpoints/alternating/bc_best.pt
python ml/train_ppo.py --godot "$GODOT" --project . --workers 4 --preset all --eval-mode all --eval-pairs 42 \
  --init-ckpt ml/checkpoints/alternating/bc_best.pt --out-dir ml/checkpoints/alternating
python ml/eval_arena.py --godot "$GODOT" --project . --workers 4 \
  --ckpt ml/checkpoints/alternating/ppo_best.pt --pairs 14 --preset blitz
```

### 3. Distill and verify a student

```sh
run=ml/checkpoints/alternating
python ml/distill_student.py --godot "$GODOT" --project . --workers 6 \
  --preset all --teacher "$run/ppo_best.pt" --out-pt "$run/distilled.pt" \
  --steps 120000 --epochs 22 --batch-size 256 --hidden-dim 128 --temp 1.5 --lr 0.0015 \
  --out-jmnet "$run/distilled.jmnet"
```

[Distillation](distill_student.py) collects teacher predictions, trains the student, exports int16 weights, then reloads and benchmarks the exported student against SkirmishAI and the teacher. To verify the exported model, repeat the comparison above with `weights="$PWD/ml/checkpoints/alternating/distilled.jmnet"`. The game continues to load `data/neural_student.jmnet` until you replace it and rebuild the export.

To continue training a student, replace `--hidden-dim 128` with `--init-ckpt path/to/student.pt` or `--init-ckpt data/neural_student.jmnet`. The checkpoint supplies the width. Choose new output paths to preserve the original model.

By default the student with the most validation moves in common with the teacher is exported. Use `--keep-epochs 2 5` to save additional checkpoints after those epochs and compare their actual match wins. The three SkirmishAI evaluations now use the same seeds as PPO's 84-game development run.

### 4. Train the compact policy on game outcomes

PPO trains against current and earlier policies and the live heuristic. It keeps the best mirrored win rate, including the initial policy, and exports `neural_student.jmnet` next to `student_best.pt`. Start with the distilled student. For a separate imitation baseline, `train_bc.py --student` can also learn directly from the demonstration shards.

The optional `--order-priors` argument adds trainable channels to a teacher or student before PPO. Its four coefficients control the initial preferences for saving initiative resources, holding groves, fielding units and approaching the enemy HQ. Add `--defense-prior 4` to encourage deploying near a threatened HQ. Both networks use the same player-visible inputs. Apply this initialization only once per training run.

For a student, `--range-priors 15 0.9 5 12 2.5 9 22 2` adds eight trainable coefficients. In order, these reward bringing the opposing HQ into range, closing on it, finding a shot outside enemy reach, covering a threat near home, getting a shot, guarding the HQ, firing on a threat and shooting beyond return range. A move scores the change from its starting hex. Deployments and troop unloads score the destination. On a later training run, loading the resulting checkpoint restores the coefficients automatically.

The movement estimate uses hex distance and the ranges of visible armies. [The engine](../src/core/MatchEngine.gd) enforces target, sight, smoke, artillery and aircraft rules. Attack choices include the engine's return-fire check. The optional coefficients use the existing version 2 observation.

In a JMNT file, bit 0 selects scaled int16 and bit 1 adds eight range coefficients after the original tensors. Bit 2 requires bit 1. It extends the range tensor to 16 coefficients and adds two rows of 14 weights for the HQ and field attack forecasts. The extra eight scores cover incoming damage, supporting fire, pressure on occupied groves, proximity to unheld groves, joint attacks, finishing fire, protecting the HQ and field exposure. Both the Python and Godot loaders also read earlier version 2 students.

Use `--league-rival data/neural_student.jmnet` to face the deployed policy on alternate league updates. The other league games sample past checkpoints. Each game finishes under the policies that started it. Student evaluations export and reload the int16 weights. Add `--keep-evals` to retain the baseline and each evaluated checkpoint for later tournaments.

Use `--solo-frac` to train against the actual Solo opponents. Each worker loads the project's `data/neural_student.jmnet` and applies the same order selection as the game. Keep this file fixed during the run. Strategist, Warden and Blitz rotate independently for each map and learner seat. An unavailable model or an illegal move stops the rollout. With `--selfplay-frac 0.18 --league-frac 0.08 --solo-frac 0.42`, the remaining 32% of games go to SkirmishAI. The default Solo fraction is zero. Per-update results use exploratory moves, so compare exported checkpoints separately with both sides playing greedily.

Refresh the Godot worker when updating the trainer. The Python client requests one extra byte per legal order to apply the game's artillery check after scoring. This leaves the network inputs and the player's legal orders intact. Greedy play uses the same fallback as Solo when the top smoke shell would spend a visible shot. Exploration excludes just the batteries with a shot, using the same mask for rollout probabilities, PPO updates and the reference policy. Smoke cards remain available. The initial grove bonus also excludes smoke and defoliation. Existing checkpoints retain their learned coefficients.

For a short run from a fresh checkout, start with the bundled student. The trainer unpacks its int16 weights into trainable floats. Prefer the full precision `.pt` parent when it is available. Write new checkpoints outside `data/` so the opponent stays fixed.

```sh
python ml/train_ppo.py --godot "$GODOT" --project . --workers 4 \
  --init-ckpt data/neural_student.jmnet --out-dir ml/checkpoints/solo \
  --preset all --eval-mode all --eval-pairs 48 --updates 4 --eval-every 2 --keep-evals \
  --selfplay-frac 0.18 --league-frac 0.08 --solo-frac 0.42 --lr 0.000025
```

For a student without order priors, initialize those channels once at the start of training.

```sh
run=ml/checkpoints/alternating
python ml/train_ppo.py --godot "$GODOT" --project . --workers 6 \
  --init-ckpt "$run/distilled.pt" --out-dir "$run/compact" --order-priors 1 1.5 0.5 0.2 \
  --preset all --eval-mode all --eval-pairs 42 --eval-every 6 \
  --updates 24 --steps-per-update 4096 --minibatch 192 --ppo-epochs 4 \
  --lr 0.00007 --critic-warmup 1 --ent-coef 0.0015 --kl-coef 0.016 \
  --rollout-temp 0.8 --selfplay-frac 0.3 --league-frac 0.1 \
  --gamma 0.997 --gae-lambda 0.975 --seed 7253
```

### 5. Test playing strength

Short evaluations rotate opposing decks across maps and blocks of 14 pairs. With `--eval-mode all --eval-pairs 42`, PPO tests 14 pairs on each map, once in each seat. This gives 84 games and 42 distinct matchups. Earlier releases reused some pairings, so compare candidates on the same schedule.

Use a fresh seed range for the final evaluation. With the 14-deck roster, `--all-matchups` gives 91 distinct deck pairings per map. Each plays four games on the same seed, so each policy plays each deck in each seat. The evaluator fails on an incomplete game. Pass `--opp-ckpt` to play against another compatible model.

Add `--solo-opponent strategist`, `--solo-opponent warden` or `--solo-opponent blitz` to run that opponent inside Godot using the bundled weights. Omit both opponent flags for SkirmishAI. Use the same `--base-seed`, map and match count to compare those four opponents on the same deals.

```sh
for map in blitz standard campaign; do
  python ml/eval_arena.py --godot "$GODOT" --project . --workers 6 \
    --ckpt data/neural_student.jmnet --preset "$map" --all-matchups --base-seed 4203000
done
```

For a release test, run the same schedule inside Godot. This calls the bundled GDScript policy on every decision and fails if the student cannot act. Each game prints its seed, decks, winner and turn count as JSON. To divide a map across processes, set `--shards=7` and run each `--shard` from 0 through 6. Pass `--weights=/absolute/path/candidate.jmnet` to test an export before installing it. Add `--opponent-weights=/absolute/path/previous.jmnet` for a direct match between two independent student instances.

```sh
for map in blitz standard campaign; do
  "$GODOT" --headless --path . --script tests/test_student_parity.gd -- \
    --all-matchups --preset="$map" --seed=4203000
done
```

## Train on Colab

The following workflow uses the Colab CLI installed in `ml/.venv`. Generate the demonstration shards locally first. The bundle includes the scripts, game data and fonts used during headless startup. It leaves out the local environment, checkpoints, game art and audio.

```sh
mkdir -p ml/runs ml/checkpoints/alternating
COPYFILE_DISABLE=1 tar -czf ml/runs/jm_bundle.tar.gz project.godot icon.svg icon.svg.import \
  src scenes shaders data assets/fonts tools/ml_worker.gd tools/ml_worker.gd.uid \
  tools/simulation_roster.json ml/.gdignore ml/*.py
session=jade-monsoon-rl
colab new -s "$session" --gpu T4
colab upload -s "$session" ml/runs/jm_bundle.tar.gz /content/jm_bundle.tar.gz
colab exec -s "$session" --timeout 600 -f ml/colab_setup.py
python ml/upload_shards.py "$session"
colab exec -s "$session" --timeout 5400 -f ml/colab_run_bc.py
colab exec -s "$session" --timeout 10800 --env JM_PPO_PRESET=refined -f ml/colab_run_ppo.py
```

[Setup](colab_setup.py) extracts the bundle into `/content/jade_monsoon`, imports the Godot project and tests the worker. [The uploader](upload_shards.py) sends local shards to `/content/shard_*.jmbin`. [Behavior cloning](colab_run_bc.py) writes `/content/checkpoints/bc_best.pt`. [The PPO launcher](colab_run_ppo.py) writes `/content/checkpoints/ppo_best.pt`.

### PPO presets

Preview a preset locally with `python ml/colab_run_ppo.py round2 --dry-run`. Select it remotely with `--env JM_PPO_PRESET=round2` in the PPO command.

| Preset | Starting point | Result |
| --- | --- | --- |
| `refined` (default) | BC | Eight foreground updates |
| `detached` | BC | Twenty background updates followed by evaluation on all three maps. Check `/content/ppo_train.log` and `/content/ppo.pid` before starting another stage. |
| `round2` | Previous PPO with BC reference | CPU-scaled updates and a copy of the best model at `/content/ppo_init.pt` |
| `selfplay` | Previous PPO as both starting model and reference | Twelve updates and a copy of the best model at `/content/ppo_best_final.pt` |

Round 2 accepts `JM_UPDATES`, `JM_STEPS`, `JM_LR`, `JM_KL`, `JM_ENT`, `JM_SEED` and `JM_INIT_CKPT` through additional `--env` flags. To resume in a fresh session, upload prior weights to `/content/bc_best.pt` and `/content/ppo_init.pt` after setup. For distillation alone, upload a teacher to `/content/ppo_best.pt`.

### Evaluate, distill and retrieve the models

After training finishes, run [evaluation](colab_run_eval.py) and [distillation](colab_run_distill.py). Both print the selected teacher path. In a session containing uploaded and newly trained weights, check that path before comparing results. Download any additional snapshots you need before stopping the VM.

```sh
colab exec -s "$session" --timeout 5400 -f ml/colab_run_eval.py
colab exec -s "$session" --timeout 10800 -f ml/colab_run_distill.py
colab download -s "$session" /content/checkpoints/ppo_best.pt ml/checkpoints/alternating/ppo_best.pt
colab download -s "$session" /content/checkpoints/student_best.pt ml/checkpoints/alternating/student_best.pt
colab download -s "$session" /content/checkpoints/neural_student.jmnet ml/checkpoints/alternating/neural_student.jmnet
colab stop -s "$session"
```
