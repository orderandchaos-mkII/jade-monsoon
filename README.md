# Jade Monsoon

A hex-based collectible wardeck strategy game built in **Godot 4.8**, set on the rain-drenched jungle mega-world **Vespera-IV**. Blend feudal orbital command, air-cav riverine operations, symbiote ecology, and dark noir espionage in tight **45–90 minute** tactical matches.

- **Marketing Site & Playable WebAssembly Demo:** `https://orderandchaos-mkII.github.io/jade-monsoon/` (served from [`docs/`](docs/))

## Key Features
- **1–3 Faction Coalition Wardecks:** Construct custom 30–45 card Wardecks (200-point standard budget + Command Firebase HQ, max 3 copies / 1 per Unique) across **5 asymmetric factions**, **Dual-Faction Gold Coalition cards**, and **Neutral Mercenaries** (**180 cards** in Core Set Wave 2):
  - **House Solari** *(Feudal Expeditionary Corps)* — High Command Rating, orbital drop-pods, noble Tacticians.
  - **7th Riverine** *(Air-Cav & Jungle Ops)* — VTOL airlift supply lines, defoliant/napalm strikes, Combined Arms infantry.
  - **The Mycelial Choir** *(Symbiote Ecologists)* — Living chimeras, regeneration, terrain Spore-Reclaim.
  - **Kuro-Noir Syndicate** *(Shadow Brokers)* — Stealth spies, sabotage, hero assassination, Fate manipulation, enclave bribery.
  - **The Rusted Chorus** *(Overgrown Colonial Relics)* — Heavy armored walkers, radar recon grids, automated collectors, +1 Hand Limit.
- **Coalition Tier Rules:**
  - **Mono-Faction (1):** Tiers I–III unlocked + **+1 Base Initiative Die** (4 dice).
  - **Dual-Faction (2):** Primary faction gets Tiers I–III; Secondary gets Tiers I–II (3 base dice).
  - **Tri-Faction (3):** Tiers I–II across all three factions for maximum tactical toolbox (3 base dice).
- **45–90 Minute Tactical Pacing:**
  - Mirrored-fairness procedural hex maps (`Blitz 11×7`, `Standard 13×9`, `Campaign 15×11`).
  - Dual Victory Conditions: **Destroy the enemy HQ** or secure contested **Amber-Resin Groves** to reach the Extraction VP goal before Round 22 Monsoon Blackout.
  - Built-in per-player **Tactical Chess Clock**.
- **Full Rules Enforcement & Fog of War:**
  - Secret simultaneous **Initiative Bidding** (winner gets 10 AP, runner-up gets 7 AP).
  - **Forward Outposts, Mobile Spawners & Supply Logistics:** Deploy 1-AP Forward Operating Bases, Mobile-Spawn APCs, Rail-Artillery Silos, Black-Market 2→1 Converters, and VTOL airlift corridors.
  - **2-Window LIFO Combat Stack:** Armies stage assaults during Action Phases, then resolve contested hexes in a dedicated Combat Phase with Pre-Combat Instants (reinforcements, supply drops, counters, stack hijack) and Window 2 Damage-on-the-Stack (Hero Fate re-rolls, wards, and combat tactics).
  - **Stealth, Recon & Covert Ops:** Tap enemy HQs to reveal their hand, sabotage collectors, assassinate heroes, defoliate jungle cover, and bribe neutral enclaves.
- **Collectible Progression & 3D Sunpillar Holographic Foils:** Start with 2 playable starter decks, 4 starter Foil Rare HQs/Heroes, 3 free Welcome Supply Drops, and Scrip/Scrap. Earn Scrip and complete Contracts to open Faction Dossiers and Mercenary Contract Crates, auto-salvage duplicates into Scrap, and craft standard or **Sunpillar 3D Holographic Foil** cards with semantic FG/BG image-only parallax. Share Wardecks with `JM1:...` deck codes.
- **Simple P2P Multiplayer (Authoritative Host):** Built on Godot 4's `ENetMultiplayerPeer` (UDP `4550`) with automatic LAN discovery (UDP `4551`). Works over LAN, Direct IP, or Tailscale/ZeroTier. The Host validates Wardecks, enforces all rules, and projects per-player Fog-of-War views so hidden hands and stealthed operatives never leak over the wire.

## Running the Game
Requires **Godot 4.8+** (or Godot 4.x).

```bash
# Open in Godot Editor
godot --editor --path .

# Or launch directly
godot --path .
```

### Playing P2P Multiplayer
1. Open **Deploy to Theater (Solo AI / P2P Lobby)**.
2. **Host:** Choose map preset, budget, and chess clock → click **HOST TABLE** (UDP port `4550`). Share your LAN or Tailscale IP with your opponent (players on the same LAN will also see the table automatically).
3. **Guest:** Enter the Host IP (or click the discovered LAN table) → click **JOIN TABLE**.
4. Both players pick a legal 1–3 faction Wardeck and click **LOCK WARDECK & READY**.

## Running Automated Headless Tests
```bash
# Core rules engine, coalition validator, Fog of War, combat, profile & AI simulation
godot --headless --path . --script res://tests/run_tests.gd

# Full UI scene smoke test (loads Main.tscn + all screens & MatchView)
godot --headless --path . res://tests/TestUISmoke.tscn
```
