# Jade Monsoon

Build a coalition, bid for initiative and fight over the Amber-Resin Groves of Vespera-IV. Jade Monsoon is a two-player hex strategy game with 350 cards, five factions and 15 headquarters. [Play the browser version](https://orderandchaos-mkII.github.io/jade-monsoon/) for solo matches or run the desktop game for LAN and direct-IP play.

## Start playing

Use **Godot 4.8** with the standard GDScript editor. From the repository root, import the assets once and launch the game.

```sh
godot --headless --path . --import
godot --path .
```

Use `godot --editor --path .` to open the project. No Python setup is needed to play. **Field Bootcamp** teaches initiative, supply, grove scoring and counters. **Advanced Ops** ends with a guided HQ assault. Each mission awards 150 Scrip and one Supply Drop on its first victory.

- **Deploy to Theater** starts a match. In Solo, pick an opponent Wardeck and an AI personality independently. **Strategist** contests groves, **Warden** reinforces a threatened HQ and **Blitz** pushes forward early. **Random** picks one of the three at the start and reveals it in the debrief.
- **Neural AI** runs offline on desktop and web. **Heuristic AI** uses tactical rules. The optional desktop **Local PyTorch** opponent uses a server on `127.0.0.1:5577` and falls back to Strategist if unavailable. See the [AI guide](ml/README.md).
- **Wardeck Architect** manages decks, crafting and `JM1:` share codes. You can save unfinished decks. On the [website](https://orderandchaos-mkii.github.io/jade-monsoon/), choose a faction, use **Copy deck code**, paste the code in Wardeck Architect and select **Load**. Launch checks the selected budget, coalition, copies and ownership.
- In the Architect, **Drops** filters the catalog to resource deliveries from your factions and neutral mercenaries. Hover over the **Drops** count to see your chance of drawing at least one in the opening six. The calculation accounts for Outposts and Firebases being set aside. **Event** still shows all events.
- The website’s **Starter supply swaps** section shows the change in your opening odds. For up to two Common shards, replace Orbital Targeting Lock with one Orbital Munitions Drop in Brass & Velvet. That moves the chance of opening with a delivery from 18.8% to 34.5%. Both free decks also have a two-card option for up to four Common shards. Each code starts from the original deck. Open your free packs before crafting. Loading a code saves a separate deck and leaves your starter in place.
- **Find Missing** shows cards you have never collected across all factions. Choose a rarity or look for **Ready** on cards you can craft with your current shards. Inspect a card to see pack odds or craft it. The collection counts include all 15 HQs and count each card once, regardless of finish.
- For a draft or shared deck, **Needed** shows cards you still need to collect, including extra copies. Check the shard cost for each rarity. Tap a card to review it and craft one copy at a time. Crafting stops at the quantity the deck needs, or at the first copy in **Find Missing**. Use the regular catalog to make extras.
- **Supply Requisition** opens packs. New players receive two starter decks, every HQ, four foils, three free packs, 250 Scrip and 120 Scrap. Finish both tutorials to bring the starting total to five free packs and 550 Scrip.
- A finished match pays **15 Scrip**. A victory earns another **10**. Each victory point adds **1**, up to **10** per match. You also earn mission rewards on losses. A player who forfeits receives no Scrip or mission progress.

<details>
<summary><strong>Daily and weekly missions</strong></summary>

The Command Hub shows active missions, progress, rewards and reset times. Every eligible match updates all relevant objectives. Scrip arrives automatically at the debrief. It lists objectives you advanced, rewards paid and how far your balance goes in the pack shop. Tutorials have their own one-time rewards.

- **Daily** missions pay **30 Scrip** each. One arrives at midnight UTC. Bank up to three unfinished dailies, including their progress. A full bank keeps its existing missions until you finish one.
- **Weekly** missions pay **100 Scrip** each. Finish ten matches for one and win four for the other. Either pays independently. Both reset Monday at midnight UTC.
- The calendar uses the device clock. Closing the game for a few days still adds missions up to the bank limit. A long session continues earning match Scrip after all available missions are paid.

</details>

<details>
<summary><strong>Reading rarity and choosing a pack</strong></summary>

Read the [card-by-card ratings](CARD_RATINGS.md) for all 350 designs, including why each rarity changed and which counters to try. Ratings describe how a card plays. Rarity governs how often it appears in packs.

Look just above the card name. The number of slanted stripes and the printed word identify its rarity. A foil has the same rarity, stats and deck limits as a regular copy. All 15 HQs start in your collection, leaving 335 distinct cards in packs.

| Stripes | Rarity | Cards in packs | Mixed slots 1–4 | Mixed final | Faction slots 1–3 | Faction final | Scrap from a regular / foil burn |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | Common | 104 | 50% | — | 59% | — | 5 / 15 |
| 2 | Uncommon | 103 | 40% | — | 29% | 29% | 10 / 25 |
| 3 | Rare | 92 | 6% | 81% | 9% | 60% | 25 / 60 |
| 4 | Epic | 36 | 4% | 19% | 3% | 11% | 60 / 150 |

Each pack costs 100 Scrip. A mixed pack has five cards with at least one Rare or Epic. A faction pack has four cards with at least one Uncommon or better. After rolling each rarity, a faction pack selects from matching cards 78% of the time when available. The remaining draws use the full pool of that rarity. Coalition Gold cards match both factions and the Mercenary Contract Crate.

For a broad collection, start with **Monsoon Supply Drops**. The fifth card and guaranteed Rare or Epic help fill gaps across factions. A faction pack can be better for a specific card or deck. There are 92 different Rares to find in packs and only 36 Epics, so completing the Rare group can take longer even though an individual Epic is harder to pull.

For a particular card, inspect it in Wardeck Architect to compare a mixed pack with the best faction pack. The chance shown includes both finishes and counts at least one copy. For example, a specific Epic appears in about 0.97% of mixed packs even though the last slot has a 19% chance of an Epic.

The shop shows the chance of opening at least one card you do not own in the selected pack. This updates after each reveal. Finding a new foil of a card you already own does not count. Hover over the guarantee label for foil chances.

When your shards can fill a gap, **Find Missing** in the shop shows how many new cards you can make right now. It opens the Architect without spending anything. The **Ready** count alongside each rarity shows how many first copies your balance covers. A Ready marker on a card means it is one of your choices.

</details>

<details>
<summary><strong>Burning duplicates and crafting cards</strong></summary>

**Two shards of one rarity craft one card of that rarity.** Burn two spare Rares, even from the same card, and you can choose any Rare you still need. Each duplicate earns one matching shard, even if it is a foil. The four balances are separate. Common (C), Uncommon (U), Rare (R) and Epic (E) shards never convert into one another.

- Open **Spares** in Wardeck Architect to see duplicates from every faction. Choose a rarity. Cards with a spare that no deck needs appear first. **In Use** means burning another copy would leave a saved or open deck short.
- Choose **Burn** or inspect a card and select **Burn spare**. Check the finish, remaining copies and return. **Keep copy** or Escape cancels. A confirmed burn is permanent. You cannot burn the last copy.
- The game burns excess pulls automatically after three copies, or one for a unique card. It keeps foils first. A new foil at the playset limit replaces a regular copy when possible, and you get the regular copy’s burn rewards.
- Use **Craft** to spend shards or **Make foil** to spend Scrap on the finish of an owned card. A foil upgrade leaves your playable count unchanged. Older saves keep their cards, Scrip and Scrap and start with zero shards.

</details>

<details>
<summary><strong>What changed in v0.11.4</strong></summary>

The Solo commanders now estimate incoming fire when moving or deploying a unit. They look for allies who can fire on the same target, opportunities to contest groves and threats to their HQ. They share a smaller model that runs offline on desktop and in the browser. The fog of war, card stats, decks and rewards stay the same.

Strategist beat the heuristic in 265 of 390 [development games](ml/README.md#v0114-neural-opponent), up from 245 wins for v0.11.3 on the same deals. Its HQ fell 33 times, down from 51.

</details>

<details>
<summary><strong>What changed in v0.11.3</strong></summary>

Solo has three personalities and a hidden Random pick. Strategist is the default. Try Warden with Iron Monsoon to practise breaking through a defended HQ, or Blitz with Verdant Bloom to practise stopping a rush. You can use any of the five opponent decks with any personality. See the [matched games](ml/README.md#solo-personalities).

Collectors require a scouted resource node. Generated maps now give both sides a reachable river landing. Joint attacks check whether artillery can actually return fire at a ground attacker in range. The board preview and both AI engines use the same check.

The neural opponent accounts for smoke, equipment, free orders and recovery cards using the information available to its player. This release keeps the existing neural weights, card stats, deck lists and rewards.

</details>

<details>
<summary><strong>What changed in v0.11.2</strong></summary>

Eighteen cards moved up in rarity and 27 moved down. Each faction has Common supply, anti-air and a combat counter. For example, Canopy Spine-Flak is now Common, Needle-Spire Watcher is Rare and Orbital Slag Hammer is Epic. Existing collections keep all their copies.

Two Solo opponents have revised decks. Verdant Bloom trades a Spore Spire Nest and a Chrysalis Brood-Hulk for a Saprophytic Surge and a Spore-Pod Lobber. Iron Monsoon trades a Reactive Slag Plating and a Swarm-Hulk Drone Rig for a Scrap-Barge Airdrop and a Sky-Sweeper Flak Tripod. Both free player decks and all card combat stats stay the same.

The Command Hub replaces the former three contracts with daily and weekly missions. Existing balances and completed rewards carry over. The new board starts fresh. Each duplicate now gives one shard of the corresponding rarity and a smaller amount of Scrap. Scrap pays for foil finishes on cards you own.

The Architect now shows collection progress by rarity, missing cards, spare copies, crafting costs by rarity and opening odds for Supply Drops. The shop shows the odds and guarantee for the selected pack. Cards show their rarity in the hand, collection, inspection view and pack reveal.

</details>

<details>
<summary><strong>What changed in v0.11.1</strong></summary>

The default Neural AI on desktop and web has trained on all 350 cards under the v0.11.0 rules. It spends more on initiative and wins more games on grove points. Look for chances to attack its HQ when it commits to a grove. See the [match results](ml/README.md#v0111-model).

</details>

<details>
<summary><strong>What changed in v0.11.0</strong></summary>

Artillery can still bombard a formation beyond its return range. Defenders can answer with fixed card hits, shield the approach, land troops forward or attack the battery with aircraft. Flak blocks overflight. See [Breaking an artillery line](#breaking-an-artillery-line) for the five faction plans.

**Equipment and battle cards**

- A field harness no longer makes its wearer Heavy. Pavise covers a distant approach. Ablative plating, reactive armor and decoys protect against different threats and break on use.
- Hallucinogenic Mist costs 3 deck points, down from 4. It cancels a third hit when defending spores. Midnight Chopper Extraction cancels a third hit when defending beyond return range. It heals the force in place.
- Hot-LZ Air-Cav Drop costs 5 deck points, down from 6. Amber Adrenal Sac adds 1 HP alongside its offensive bonuses.
- Eleven strikes now deal their printed hits even when the defending weapons cannot fire back. Check **2 TO BOTH** before playing a card that also hits your own side. Combat cards show the dice or hits for the side playing them.

**Prices and durability**

| Card | Change |
| --- | --- |
| Freelance Supply Convoy | Delivers 1 Manpower instead of 2. Still delivers 1 Alloy and 1 Juice. |
| Sun-Arc Light Battery | 2 → 3 Alloy |
| Hired 81mm Mortar Crew and Corona Suppression Tank | 1 → 2 Alloy each |
| Forgemaster Unit-44 | 5 → 4 HP |
| Black-Van Cell Carrier, High Seraph Aurelia and Wing-Marshal Vance-Sterling | 2 → 1 Manpower each |
| Orbital Drop-Beacon Array | 2 → 1 Resin |

**Headquarters and support**

Bastion Aurelia projects supply five hexes. The Mother Frond refunds 1 Resin on the first attachment paid with Resin. Blue Note Riverbarge refunds 1 Manpower on the first enclave bribe if the final bill is at least two resources. Command Barge Mekong-4 enables river landings within three hexes. Each generated map has a mirrored pair of channels within that reach. Monolith Relay-01 gains radar, and Iron-Slag Bastion Core trades Heavy Armor for Pavise.

Chrysalis Vat draws the next Tech on construction. Underground Synth-Den does the same if you have no Tech in hand. Automated Doctrine Core waives the first development fee. The [playbook](tools/playbook.json) contains the five website decks and seven benchmarks for testing them.

</details>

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

Build **Collectors** on open resource nodes within supply range. Scout the node first, even on a grove marked from orbit. Once you have seen the node, you can still build there if fog returns.

Select a **Tech** card and click a highlighted friendly army. Its unit equips the item immediately. If a hero is alone, the hero gets it. A cyan hex nut marks equipped forces. Select the hex to see who carries each item, then open the unit's dossier for its current stats and abilities.

Press **P** to pass once. If your opponent acts after you pass, you can act again. If they have already passed, the button changes to **End Operations** or **End Attacks**. Its second line tells you what happens next. Two consecutive passes close the phase. The first passer opens Attacks or gets the first battle pick. Players alternate battle picks when there are multiple engagements. Only participants can choose private battles.

Under **Auto Pass**, select **All** (**A**) to pass every turn or **If No Orders** (**N**) to pass only when you have no legal orders. An empty hand can still leave you with a move, ability, draw or attack. Select the active button or press its key again to switch it off. Both modes reset at each phase change. Neither skips bidding or combat responses. Practise both in round two of Field Bootcamp.

During Attacks, cyan **0 CTR** means the visible defenders cannot return weapon fire against your selected army or any ally already committed to that target. Artillery needs a ground attacker at least two hexes away and within range. A hero or facility can supply direct fire. Defenders still roll for blocks and can play strikes at any distance. **2 TO BOTH** warns that your own formation also takes hits.

During a battle, click or tap a highlighted card in your hand to play it. Dimmed cards are unavailable in the current window. You can still inspect them with a right-click or long press. Check your hand again after the dice roll, when new responses and Hero Fate become available. The last response on the stack resolves first.

### Breaking an artillery line

Smoke buys time. Cover your approach, then get adjacent to the guns to deny their indirect fire. A defender can answer with a screen of troops, radar or Anti-Air. Card strikes and dice still matter when the battery is out of reach.

| Faction | Orders to try | How the opponent can respond |
| --- | --- | --- |
| House Solari | Send Flank Lancers from a **FWD** hex two steps from a base. Pavise stops one hit each battle if every attacker is beyond the formation’s maximum reach. | Bring a closer attacker into the assault to bypass the shield. |
| 7th Riverine | Deploy Pathfinders on the second ring or fly infantry and recon from a Heliport to **AIR**. The Mekong HQ opens **RIVER** landings. | Occupy the approach or stand next to the landing zone. Ion storms ground flights. |
| Mycelial Choir | Bring a hidden Stalker within one hex of spore terrain for an extra point of movement. Build a Sensor Web on a friendly army’s spore hex just outside supply. | Reveal the Stalker and clear its path of spores. |
| Kuro-Noir | Deploy a Viper or Wetwork Cell on **FLANK** in the visible enemy half, at least three hexes from the enemy HQ. It arrives exposed and can attack. Movement and covert orders are already spent. | Cover the landing with radar within three hexes, or answer with your next order. |
| Rusted Chorus | Equip ablative plating, launch Hounds from a forward base or deploy troops beside a Mobile Assembly Hulk on **APC**. | A small long-range hit can spend the plate. Close attackers bypass it. |

Pay the full card cost on special deployments. Each side gets one **AIR**, one **RIVER** and one **APC** landing per round if eligible. An ordinary deployment takes priority. To equip a unit, select a Tech and click its army. The troop gets it first, or the hero if alone. A **NO SPY** label means the recipient lacks Stealth and can still use the other bonuses. The sector panel shows **READY** or **SPENT** for breakable shields. Only the strongest applicable shield protects the formation. Wards and dice resolve before shields, so prevented damage never consumes a one-use plate.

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

Desktop saves live in Godot's `user://jade_monsoon_profile.json`. Browser saves belong to that site's storage in the current browser profile. A deck code preserves a list. Clearing site data also clears your cards, currencies and missions. If the browser renders only a few frames a second, check that graphics acceleration is enabled and give the game time to save before closing the tab. The game writes a temporary file before replacing a save. It preserves a damaged original with a `.corrupt` suffix before recovery. A warning appears in the command hub if recovery was necessary or saving is blocked.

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
godot --headless --path . --script tests/test_ai_mechanics.gd
godot --headless --path . --script tests/test_maps.gd -- 1000
godot --headless --path . --script tests/test_student_parity.gd
godot --headless --path . --script tools/ml_worker.gd -- --mode=selftest --games=14 --preset=blitz
for scene in TestUISmoke TestLobbyDeck TestMatchUI TutorialClicks; do
  godot --headless --path . "res://tests/${scene}.tscn" || exit 1
done
```

The [AI mechanics test](tests/test_ai_mechanics.gd) starts every HQ and presents every hand card in a legal position. It records the AI's choice before it exercises any card the AI declined. Add `-- --details` to see both lists by card ID. The map test checks that both seats have a legal Mekong landing on each generated board. See the [AI guide](ml/README.md#check-the-worker-and-embedded-model) for the desktop, PyTorch and browser comparison.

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
godot --headless --path . --script tests/collection_sim.gd -- --players=100 --wins=50 --extras=0
```

The live audit follows two matches in detail. The balance report plays 100 games across the five starter decks at five seeds. Use `--seeds=50` for 1,000 matches. The tournament plays 182 games at one seed using those starters and the [nine shared simulation decks](tools/simulation_roster.json). Each pairing swaps seats on the same map seed. Both reports use Bradley–Terry ratings centered on 1,000 within their own fields. Small samples and win rates conditional on drawing a card can be misleading.

The [collection simulation](tests/collection_sim.gd) checks the target of roughly four months to collect one of each card at 20 matches a week. It plays the two free lists on three maps in both seats, then samples match results by win rate. Each simulated account completes both tutorials, plays over five days a week, buys mixed packs and spends automatic shards every five packs on randomly selected missing cards. It only makes extra copies after completing that rarity. It prints the median and 10th–90th percentiles for matches and the median number of packs bought with Scrip for both goals. CI samples 64 accounts with three seeds per map. For the standard plan, it prints the number who finish by match 348 and warns if the median shifts more than half a month away from four months.

With `--players=512 --seeds=16`, the simulator sampled 96 starter matches. At 50% wins, 242 of the 512 accounts had every card by match 348. The median was **350 matches** (17½ weeks) for all 350 names. The middle 80% took 323–384 matches. A full playable set of 934 copies took a median of 577 matches. The median pack counts were 170 and 275 purchases with Scrip respectively, plus the five free packs. These figures include crafting and assume no voluntary burns. The same test took 362 matches at 40% wins, 388 for weekend play and 378 when players spent a quarter of their crafts on extra copies whenever possible. Saving for particular decks changes the pace.

Use `--weekend` to spread those 20 matches across Saturday and Sunday, `--wins=40` for a 40% win chance or `--extras=25` for a 25% chance to make an extra copy when both options exist. The sim uses in-memory profiles with independent random seeds for payouts, packs and recipes.

### Parallel deck testing

After importing the game, run the [deck league](tools/deck_league.py) with Python 3 and Godot. Each headless worker plays a batch under the normal rules and fog of war, skipping animations and history. The default uses two heuristic players. No training environment or GPU is needed.

```sh
python3 tools/deck_league.py ml/runs/sweep --sweep full --workers 8 --minutes 120 --seed 51000000
```

The [sweep](tools/deck_sweep.py) builds **two fresh decks per pairing**. It interleaves Blitz, Standard and Campaign. Each Wardeck has 30–45 cards, costs at most 200 points and favours Siege, Air, Armor, Range, Counters or Raids. These preferences can overlap. Generated lists ignore collection ownership.

| Goal | Options | Distinct decks | Pairings |
| --- | --- | ---: | ---: |
| Cover all size × preference pairs, HQ × preference pairs and coalition pairs on **each** map | `--sweep maps` | 27,936 | 13,968 |
| Then cover all 55 coalitions × 6 preferences against one another **across** the maps | `--sweep full` | 109,230 | 54,615 |
| Cover every coalition × preference pairing on **each** map | `--sweep full --pairs 163845` | 327,690 | 163,845 |
| Include every legal HQ choice in the matchups | `--sweep full --pairs 490545` | 981,090 | 490,545 |
| Play one million games, every coalition × preference × HQ pairing on at least two maps | `--sweep full --pairs 1000000` | 2,000,000 | 1,000,000 |
| Cover every coalition × preference × HQ pairing on **each** map | `--sweep full --pairs 1471635` | 2,943,270 | 1,471,635 |
| Test every deck against three different opponents, one per map | `--cycles 32 --varied --rounds 3` | 10,574 | 15,861 |
| Compare many opponents with generated decks fixed at 35 cards and 18 units | `--cycles 6 --rounds 1003` | 1,994 | 999,991 |

The 96 size and preference combinations give 96 × 97 / 2 = 4,656 unordered pairs including mirrors. The first 4,656 games on each map also cover the two smaller sets of pairs. The full sweep includes that schedule. The 330 coalition and preference combinations have three HQs apiece, giving 990 × 991 / 2 = 490,545 pairs. Later passes rotate maps and deck sizes. Coverage counts opposing lists. A listed card may never be drawn or played.

Use `--pairs` to cap a sweep at any size, for example `--sweep full --pairs 300`. For more than 54,615 pairings, the runner generates one block at a time. Each `block-XX` folder holds its own deck indices, match IDs, results and restart checks. The parent summary combines their counts. In leagues without `--sweep`, each cycle adds 330 decks to the 14 reference decks and each round gives every deck a new opponent.

- **Resume** by repeating the same command. You can change the worker count, batch size and time limit. The runner measures elapsed time from the start of setup, so clock corrections do not affect `--minutes`. Workers finish active games and save the report even if that takes them past the limit. Omit `--minutes` to finish the schedule. Use a new folder if the game, roster or schedule changes.
- **Measure throughput** using the overall rate printed at the end. It counts only new games and includes startup and reporting. The progress lines show play speed within the current block. For a quick test, add `--pairs 300` in a separate folder to skip building the full roster.
- **Check promising decks** against fresh opponents before ranking them. Pass an even number of deck objects as a JSON array via `--roster my_decks.json`. Set `--rounds` to one less than the deck count for a round robin. Use a new seed and `--maps all --players neural --mirrored` to swap seats or `--players mixed --mirrored` to try each AI on each deck in both seats.
- **Compare personalities** with `--players neural --personality warden --opponent-personality blitz --mirrored`. Each pair plays four games on the same deal, giving both styles each deck in each seat. Use `--players mixed --personality random` to try a seeded mix against the heuristic. The match records identify the style that played.
- **Inspect results** in `summary.json` and `matches.jsonl`. Each game records the map, seed, deck indices in `decks.json` (`decks.json.gz` for sweeps), winner (0 for left, 1 for right), ending and combat statistics. Clears count attacker victories against another player. Advances count those victories where the attacking side occupies the target afterwards, including reinforcements. Sieges count battles with Siege in the attacking force.
- **Compare strategies** in `summary.json`. For example, `matchups.blitz.heuristic.Range.Siege` counts how often the heuristic played Range against Siege on Blitz, its wins, left seats, battles, clears and advances. Both seats contribute to the table. Divide wins by games to compare success, and advances by battles to compare ground taken. Decks outside the six styles appear as `Other`.
- **Audit card use** with `--record-cards`. The larger log includes opening hands, each player's plays in order and cards left in the draw pile. The summary counts player-games with each non-HQ card listed, in the opening hand, drawn from the deck or played. Draws include final upkeep. Plays include recovered cards and cards subsequently countered, so a card can be played without being drawn from that deck.

### Testing counters

The [counterplay test](tools/counterplay.py) runs 30 single-faction decks through the same league. Each faction has six plans in [counter_decks.json](tools/counter_decks.json). Balanced includes mobility, long range, anti-air and Siege. Battery concentrates fire from a distance. Grove rush races to score. Flank tries to reach the back line. Blockade protects objectives. Siege attacks fortifications. Each faction keeps its HQ and 16 support cards fixed while changing 20 units.

```sh
# Five public faction guides and seven benchmark decks
python3 tools/counterplay.py ml/runs/playbook --roster tools/playbook.json --players heuristic --sets 1 --workers 4
# Full 30-deck field
python3 tools/counterplay.py ml/runs/field --players heuristic --sets 1 --workers 4
python3 tools/counterplay.py ml/runs/field --players heuristic --sets 3 --holdout 2 --workers 4
python3 tools/counterplay.py ml/runs/check --players neural --sets 3 --holdout 2 --workers 4 --seed 83000000
```

One set plays all 435 distinct pairs on all three maps, swapping seats on each deal for 2,610 games. Increase `--sets` to add fresh deals. Repeat a command to resume. Pass `--roster` with an edited copy of the generated `roster.json` to try new lists in a fresh folder. Use an even number of distinct decks with unique names and a `style` for each.

1. In `counterplay.json`, find the strategies winning most often against other styles. Inspect individual deck matchups under `opponents`.
2. For each faction, look under `against` for a deck that beats the leader but loses ground `elsewhere`. Test that deck against the rest of the field. A deck that dominates everything becomes the next target.
3. Check each `Balanced` deck by opening hand. The `two_orders` group can afford two troops (units or heroes), or a troop plus a collector. The `collector_and_reserve` group can afford a troop plus a collector and has a second troop in hand. These groups are exclusive, with the latter taking precedence. All other hands are `limited`. This measures options before bidding, supply events or extra draws.
4. Reserve fresh deals with `--holdout`. The second command reuses the first set to choose challengers and tests them in two new sets. For each strategy and deck, `confirmation` chooses the best performer from each faction using a different style. Ties favour the deck with fewer wins elsewhere. Compare its `held_out` wins against the target with its `elsewhere` wins in the same new sets. A challenger can still lose to the target. One set gives only three independent map seeds per deck pair.
5. Keep the split fixed while interpreting results. The top-level tables pool all sets. Use the separate confirmation figures for decisions, repeat with the other AI and try any changes in a fresh folder.

## Build the website

Install the Godot 4.8 Web export templates and import the project first. Set `GODOT_BIN` if the executable is outside your PATH.

```sh
python3 tools/build_web.py
python3 -m http.server 8090 --bind 127.0.0.1 --directory build/site
```

Open [the local site](http://127.0.0.1:8090/). The builder stages the website, renders the gallery from the game data, copies shared fonts and exports a single-threaded Web build. It verifies the files before replacing `build/site/`. The generated directory stays out of Git.

With Playwright and Chromium installed, run `node tests/check_web.cjs` against the local server. CI checks both launch modes, error recovery and [the browser AI’s decisions](ml/README.md#check-the-worker-and-embedded-model). Pages deploys the verified build from `main`. You can delete `build/site/` after testing to reclaim local storage.
