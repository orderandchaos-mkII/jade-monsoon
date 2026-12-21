#!/usr/bin/env python3
"""
Jade Monsoon Quantitative Card Balance Linter ("Jade Monsoon Vanilla Test").
Validates all cards in data/cards.json against mathematical power-to-cost curves,
multi-resource pip discounts, Deck Point scaling, and 4-resource demand ratios.
"""

import json
import math
import statistics
import sys
from pathlib import Path

CARDS_PATH = Path("/Users/orderandchaos/code/hex-battler/data/cards.json")
DECKS_PATH = Path("/Users/orderandchaos/code/hex-battler/data/starter_decks.json")

# Keyword weights calibrated to MatchEngine + CombatResolver EV
ABILITY_WEIGHTS = {
    "combined_arms": 1.4,
    "airlift": 2.4,
    "drop_pod": 1.8,
    "heavy_armor": 2.0,
    "breakthrough": 1.2,
    "artillery_barrage": 2.0,
    "sniper": 1.8,
    "stealth_strike": 1.6,
    "regen": 1.5,
    "defoliate": 1.5,
    "spore_reclaim": 1.0,
    "radar_array": 1.2,
    "spy": 1.5,
    "sabotage": 1.6,
    "assassinate": 2.0,
    "tactician": 1.8,
    "scientist": 1.5,
    "bribe_master": 1.2,
    "harvest_bonus": 1.8,
    "hand_plus_1": 1.8,
    "apex_firepower": 3.5,
    "anti_air": 1.4,
    "siege": 1.8,
    "flanker": 1.4,
    "volatile": 1.5,
    "suppress": 1.4,
    "pillage": 1.5,
    "mobile_spawn": 2.2,
}

# Target efficiency band (PowerScore / EffectiveCost) per Tier
# Progressive scaling: higher Tiers give HIGHER power density per effective resource
# to reward late-game survival & Mono/Dual deckbuilding (rewarding high-tier survival curves)
TIER_TARGET_EFF = {
    1: 3.30,
    2: 3.45,
    3: 3.65,
}
TOLERANCE = 0.22  # Flag any unit/hero deviating > +/-22% from its Tier target


def unit_power_score(c: dict) -> float:
    ct = c["card_type"]
    atk = c.get("attack", 0)
    dfn = c.get("defense", 0)
    hp = c.get("hp", 0)
    mov = c.get("move", 0)
    rng = c.get("range", 1)
    stl = c.get("stealth", 0)
    rcn = c.get("recon", 1)
    sup = c.get("supply_range", 0)
    abs_list = c.get("abilities", [])

    # Core combat body (HP weighted slightly higher because attrition eats HP first)
    body = atk * 1.05 + dfn * 0.95 + hp * 1.25
    # Mobility, reach, mobile supply & recon utility
    util = mov * 0.55 + max(0, rng - 1) * 1.15 + stl * 0.45 + max(0, rcn - 2) * 0.45 + sup * 1.10
    kw = sum(ABILITY_WEIGHTS.get(a, 1.0) for a in abs_list)

    # Hero leadership premium (Command Rating + Fate Points — each Fate ≈ +1.5 hits!)
    hero_bonus = 0.0
    if ct == "hero":
        hero_bonus = max(0, c.get("command_rating", 2) - 2) * 1.1 + c.get("fate", 0) * 1.35

    # Tier III Apex innate combat edge (+1 auto-hit in CombatResolver)
    apex_bonus = 3.5 if (c.get("tier", 1) == 3 and ct == "unit") else 0.0
    return body + util + kw + hero_bonus + apex_bonus


def effective_cost(c: dict) -> float:
    cost = c.get("cost", {})
    raw_res = sum(cost.values())
    ap = c.get("ap_cost", 1)
    # Implicit Card-Slot + Base 1 AP tempo floor (+1.0 resource equivalent card-economy floor)
    card_tempo_floor = 1.0
    # Multi-resource pip discount: requiring 3-4 distinct currencies is harder (multi-currency coalition complexity discount)
    distinct_types = sum(1 for v in cost.values() if v > 0)
    pip_discount = 0.0 if distinct_types <= 2 else (0.35 if distinct_types == 3 else 0.70)
    # Resin is scarcer than MP/AL (+0.20 weight per Resin pip); extra AP beyond 1 costs tempo
    resin_premium = cost.get("resin", 0) * 0.20
    ap_weight = max(0, ap - 1) * 0.85
    # Unique cap (1-of) slightly reduces deck consistency, worth a small stat discount
    unique_disc = 0.35 if c.get("unique", False) else 0.0
    return max(2.0, card_tempo_floor + raw_res + resin_premium + ap_weight - pip_discount - unique_disc)


def main() -> int:
    cards = json.loads(CARDS_PATH.read_text())["cards"]
    decks = json.loads(DECKS_PATH.read_text())["starter_decks"]
    by_id = {c["id"]: c for c in cards}

    print(f"=== JADE MONSOON CARD FORMULA LINTER ({len(cards)} CARDS) ===\n")

    # 1. Unit & Hero Vanilla Test Audit
    flags = []
    fac_effs = {f: [] for f in ["solari", "riverine", "mycelial", "kuronoir", "rusted", "neutral"]}
    gold_effs = []
    tier_effs = {1: [], 2: [], 3: []}

    for c in cards:
        if c["card_type"] not in ("unit", "hero"):
            continue
        ps = unit_power_score(c)
        ec = effective_cost(c)
        eff = ps / ec
        tier = c.get("tier", 1)
        target = TIER_TARGET_EFF[tier]
        dev = (eff - target) / target

        if len(c.get("coalition_factions", [])) >= 2:
            gold_effs.append(eff)
        else:
            fac_effs.setdefault(c["faction"], []).append(eff)
        tier_effs[tier].append(eff)

        if abs(dev) > TOLERANCE:
            tag = "OVERPOWERED" if dev > 0 else "UNDERPOWERED"
            flags.append((dev, tag, c["id"], c["faction"], tier, c["card_type"], sum(c["cost"].values()), c["deck_points"], round(ps, 1), round(ec, 2), round(eff, 2), target))

    print("[1] TIER EFFICIENCY CURVE (Target: T1=3.30 -> T2=3.45 -> T3=3.65)")
    for t in (1, 2, 3):
        vals = tier_effs[t]
        print(f"  Tier {t}: n={len(vals):2d} | avg={statistics.mean(vals):.2f} | min={min(vals):.2f} | max={max(vals):.2f} | target={TIER_TARGET_EFF[t]:.2f}")

    print("\n[2] FACTION UNIT/HERO POWER PARITY (Target: all factions within +/-8% of mean)")
    all_u = [v for arr in fac_effs.values() for v in arr] + gold_effs
    global_mean = statistics.mean(all_u)
    fac_warnings = 0
    for f, vals in fac_effs.items():
        if not vals:
            continue
        m = statistics.mean(vals)
        pct = (m - global_mean) / global_mean * 100.0
        mark = "  <-- OUT OF BAND" if abs(pct) > 8.0 else "  [OK]"
        if abs(pct) > 8.0:
            fac_warnings += 1
        print(f"  {f:10s}: avg={m:.2f} ({pct:+5.1f}% vs mean {global_mean:.2f}){mark}")
    if gold_effs:
        gm = statistics.mean(gold_effs)
        gpct = (gm - global_mean) / global_mean * 100.0
        print(f"  {'gold(2f)':10s}: avg={gm:.2f} ({gpct:+5.1f}% vs mean {global_mean:.2f})  [INFO]")

    print(f"\n[3] INDIVIDUAL CARD OUTLIERS (>{int(TOLERANCE*100)}% from Tier Target): {len(flags)} flagged")
    for fl in sorted(flags, key=lambda x: -x[0]):
        print(f"  [{fl[1]:12s} {fl[0]*100:+5.1f}%] {fl[2]:20s} ({fl[3]:8s} T{fl[4]} {fl[5]:4s}) res={fl[6]:2d} pts={fl[7]:2d} | PS={fl[8]:4.1f} EC={fl[9]:4.2f} eff={fl[10]:.2f} (tgt {fl[11]:.2f})")

    # 2. 4-Resource Demand Balance Audit
    print("\n[4] 4-RESOURCE DEMAND vs BASELINE HQ SUPPLY (2 MP : 2 AL : 2 JU : 1 RS)")
    totals = {rk: sum(c.get("cost", {}).get(rk, 0) for c in cards) for rk in ["manpower", "alloy", "juice", "resin"]}
    grand = sum(totals.values())
    supply_share = {"manpower": 2/7, "alloy": 2/7, "juice": 2/7, "resin": 1/7}
    for rk in ["manpower", "alloy", "juice", "resin"]:
        share = totals[rk] / max(1, grand)
        print(f"  {rk:10s}: {totals[rk]:3d} pips ({share*100:4.1f}% demand vs {supply_share[rk]*100:4.1f}% HQ trickle)")

    # 3. Starter Deck Legality Check
    print("\n[5] STARTER DECK BUDGET CHECK")
    for d in decks:
        cc = sum(x["count"] for x in d["cards"])
        pts = sum(by_id[x["id"]]["deck_points"] * x["count"] for x in d["cards"])
        ok = "OK" if (30 <= cc <= 45 and pts <= 200) else "INVALID!"
        print(f"  {d['name']:26s}: {cc:2d} cards, {pts:3d}/200 pts [{ok}]")

    print(f"\nLINT SUMMARY: {len(flags)} card outliers, {fac_warnings} faction parity warnings.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
