# Jade Monsoon

Build a coalition, bid for initiative and fight over the Amber-Resin Groves of Vespera-IV. Jade Monsoon is a two-player hex strategy game with 350 cards, five factions and 15 headquarters. [Play the browser version](https://orderandchaos-mkII.github.io/jade-monsoon/) for solo matches or run the desktop game for LAN and direct-IP play.

## Start playing

Use **Godot 4.8** with the standard GDScript editor. From the repository root, import the assets once and launch the game.

```sh
godot --headless --path . --import
godot --path .
```

Use `godot --editor --path .` to open the project. No Python setup is needed to play. **Field Bootcamp** teaches initiative, supply, grove scoring and counters. **Advanced Ops** ends with a guided HQ assault. Each mission awards 150 Scrip and one Supply Drop on its first victory.

- **Deploy to Theater** starts a match. The default Neural AI runs offline on desktop and web. Heuristic AI uses tactical rules. The optional desktop Local PyTorch opponent uses a server on `127.0.0.1:5577` and falls back to the embedded model if unavailable. See the [AI guide](ml/README.md).
- **Wardeck Architect** manages decks, crafting and `JM1:` share codes. You can save unfinished decks. Launch checks the selected budget, coalition, copies and ownership.
- **Supply Requisition** opens packs. New players receive two starter decks, every HQ, four foils, three free drops, 250 Scrip and 120 Scrap. Cards beyond the copy limit yield Scrap. Forfeiting grants no rewards or contract progress to the player who concedes.

### Controls

Select a card or unit, then click a highlighted hex. Right-click a card for its dossier. On touchscreens, tap a card to select it or hold and release to inspect it. Hover, focus or select an ability to read its rule. Scroll to zoom, right-drag to pan, and choose **Fit View** to recenter. Escape cancels targeting or backs out of a dialog. On desktop use F11 or Alt+Enter for fullscreen. Landscape and fullscreen give the board more room on phones.

**AI 2×** speeds up solo move playback. **Quick Results** in solo battles advances the result after four seconds. You still choose combat responses and can review the battle log. A successful wiretap exposes **Spy Intel** while the effect lasts.

## Match rules

Choose one HQ from your primary faction and 30–45 other cards. The standard budget is 200 points. Solo also supports 250, and multiplayer supports 150, 200 and 250. Include up to three copies per card, or one copy for Unique cards. Neutral mercenaries fit any coalition. Gold cards require both named factions.

| Coalition | Available tiers | Base initiative dice |
| --- | --- | ---: |
| One faction | I–III | 4 |
| Two factions | I–III for the primary, I–II for the secondary | 3 |
| Three factions | I–II for each | 3 |

Each round starts with a sealed bid. Spend Manpower, Alloy, Juice or Resin for extra dice, up to eight total. Each bidder's clock runs until they submit. The winner opens **Operations**. Players alternate one order at a time. Cards still cost the resources printed on them.

During **Operations**, deploy cards, move, unload troops, lay smoke or use abilities. Each player can draw one extra card and develop one tactic per round. A Lab or Scientist allows more than one Tech attachment. During **Attacks**, commit armies to assaults or fire silos. A unit that moved can still attack. A unit that fired smoke or entered stealth must wait until next round.

Press **P** to pass once. If your opponent acts after you pass, you can act again. If they have already passed, the button changes to **End Operations** or **End Attacks**. Its second line tells you what happens next. Two consecutive passes close the phase. The first passer opens Attacks or gets the first battle pick. Players alternate battle picks when there are multiple engagements. Only participants can choose private battles.

Under **Auto Pass**, select **All** (**A**) to pass every turn or **If No Orders** (**N**) to pass only when you have no legal orders. An empty hand can still leave you with a move, ability, draw or attack. Select the active button or press its key again to switch it off. Both modes reset at each phase change. Neither skips bidding or combat responses. Practise both in round two of Field Bootcamp.

During a battle, click or tap a highlighted card in your hand to play it. Dimmed cards are unavailable in the current window. You can still inspect them with a right-click or long press. Check your hand again after the dice roll, when new responses and Hero Fate become available. The last response on the stack resolves first.

Hold more groves than your opponent at upkeep to score the difference in victory points (VP). Reach the VP goal or destroy the enemy HQ to win. At the round limit, VP breaks the tie first, then grove ownership, fielded forces and finally a random draw.

| Map | Size | VP goal | Round limit |
| --- | ---: | ---: | ---: |
| Blitz Delta | 11 × 7 | 10 | 16 |
| Monsoon Sector | 13 × 9 | 14 | 22 |
| Deep Canopy | 15 × 11 | 16 | 26 |

### Desktop multiplayer

1. Both players open **Deploy to Theater → Multiplayer P2P** on the same game version.
2. The host chooses a map, clock, budget and UDP game port (default 4550), then selects **Host Table**. LAN discovery uses UDP 4551 and advertises the chosen game port.
3. The guest selects the discovered table or enters the host address and port and selects **Join Table**.
4. Both players choose a deck and select **Lock Wardeck & Ready**.

The host validates actions and sends each player their own view of the match. Standard tables rely on locally reported collections. **All-Access** allows unowned cards and retains deck construction limits. Play with trusted peers. There is no central account or collection authority.

### Saves

Desktop saves live in Godot's `user://jade_monsoon_profile.json`. Browser saves belong to that site's storage in the current browser profile. Keep a copy of deck codes before clearing site data. The game writes a temporary file before replacing a save. It preserves a damaged original with a `.corrupt` suffix before recovery. A warning appears in the command hub if recovery was necessary or saving is blocked.

## Project layout

| Area | Source |
| --- | --- |
| Game, AI, networking and UI | Godot GDScript in [src/](src/), [scenes/](scenes/) and Godot resources |
| Cards, factions, decks and tutorials | JSON in [data/](data/) |
| Art, sound effects and rendering | [assets/](assets/) and Godot Shading Language in [shaders/](shaders/) |
| Model training and evaluation | Python with PyTorch in [ml/](ml/), GDScript [worker](tools/ml_worker.gd) and bundled [student weights](data/neural_student.jmnet) |
| Website | HTML, CSS and JavaScript in [docs/](docs/), Godot WebAssembly export and [web shell](tools/web_shell.html) |
| Tests and CI | GDScript, Python and Playwright in [tests/](tests/), GitHub Actions [workflow](.github/workflows/ci.yml) |

Each card has a base image and depth map. A card with a useful foreground cutout also uses background and foreground layers. Set `foil_layers` to `1` in the card record for single-layer art. Keep the corresponding Godot `.import` and `.uid` files with their sources.

## Verification

Run these checks after importing the project. The Python card linter uses only the standard library. It fails on invalid content and reports balance estimates separately.

```sh
python3 tools/lint_cards.py
godot --headless --path . --script tests/run_tests.gd
godot --headless --path . --script tests/test_visibility.gd
godot --headless --path . --script tests/test_maps.gd -- 1000
godot --headless --path . --script tests/test_student_parity.gd
godot --headless --path . --script tools/ml_worker.gd -- --mode=selftest --games=14 --preset=blitz
for scene in TestUISmoke TestLobbyDeck TestMatchUI TutorialClicks; do
  godot --headless --path . "res://tests/${scene}.tscn" || exit 1
done
```

For a two-peer loopback test, run `godot --headless --path . res://tests/TestP2PPeer.tscn -- host standard` and the same command with `client standard` in another terminal. Use `all_access` on both sides to test that setting.

For visual checks, launch `tests/CaptureScreens.tscn` or `tests/PlaytestUI.tscn` at 1280 × 720 with a rendering display. Before taking screenshots, `CaptureScreens` checks all four foil styles at three angles. It fails if the foil changes pixels beyond the card face or disappears from the face.

Set `SNAP_OUT_DIR` to choose the output directory. The default is a scene-specific folder under the OS cache.

### Refresh the launch trailer

The recorder stages a bid, alternating orders, Auto Pass and two combat windows through the game UI. To replace the gameplay and closing titles, use the original trailer for the opening, HQ montage and audio track. The editor needs FFmpeg with `drawtext` and `libx264`.

```sh
mkdir -p build/trailer
git show v0.10.0:docs/media/jade_monsoon_promo.mp4 > build/trailer/master.mp4
SNAP_OUT_DIR="$PWD/build/trailer/frames" godot --path . --fixed-fps 30 res://tests/PromoRecorder.tscn
python3 tools/build_trailer.py build/trailer/frames build/trailer/master.mp4 build/trailer/preview.mp4
```

Review the preview before copying it to `docs/media/jade_monsoon_promo.mp4`. The website uses the game version to refresh cached copies.

### Simulations

```sh
godot --headless --path . --script tests/playtest_live_match.gd
godot --headless --path . --script tests/balance_sim.gd -- --seeds=5
godot --headless --path . --script tests/elo_tournament.gd -- --seeds=1
```

The live audit follows two matches in detail. The balance report plays 100 games across the five starter decks at five seeds. Use `--seeds=50` for 1,000 matches. The tournament plays 182 games at one seed using those starters and the [nine shared simulation decks](tools/simulation_roster.json). Each pairing swaps seats on the same map seed. Both reports use Bradley–Terry ratings centered on 1,000 within their own fields. Small samples and win rates conditional on drawing a card can be misleading.

## Build the website

Install the Godot 4.8 Web export templates and import the project first. Set `GODOT_BIN` if the executable is outside your PATH.

```sh
python3 tools/build_web.py
python3 -m http.server 8090 --bind 127.0.0.1 --directory build/site
```

Open [the local site](http://127.0.0.1:8090/). The builder stages the website, renders the gallery from the game data, copies shared fonts and exports a single-threaded Web build. It verifies the files before replacing `build/site/`. The generated directory stays out of Git.

With Playwright and Chromium installed, run `node tests/check_web.cjs` against the local server. CI checks both launch modes, error recovery and [the browser AI’s decisions](ml/README.md#check-the-worker-and-embedded-model). Pages deploys the verified build from `main`. You can delete `build/site/` after testing to reclaim local storage.
