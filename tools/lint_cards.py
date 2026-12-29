#!/usr/bin/env python3
"""Check shipped card and deck data. Only data errors fail the command.

Run python3 tools/lint_cards.py from the project root. The balance report is
a relative screen for playtesting, not a prediction of match outcomes.
"""

import json
import sys
from collections import Counter, defaultdict
from math import comb
from pathlib import Path
from statistics import mean, median

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ("manpower", "alloy", "juice", "resin")
TROOPS = ("unit", "hero")
OPENING_HAND = 6
TOLERANCE = 0.22

# Heuristic values for unit and hero abilities. Buildings are checked for
# valid abilities but excluded from troop comparisons.
ABILITY_WEIGHTS = {
    "combined_arms": 1.4, "airlift": 2.4, "drop_pod": 1.8, "heavy_armor": 2.0,
    "breakthrough": 1.2, "artillery_barrage": 2.0, "sniper": 1.8,
    "stealth_strike": 1.6, "regen": 1.5, "defoliate": 1.5, "spore_reclaim": 1.0,
    "radar_array": 1.2, "spy": 1.5, "sabotage": 1.6, "assassinate": 2.0,
    "tactician": 1.8, "scientist": 1.5, "bribe_master": 1.2, "hand_plus_1": 1.8,
    "anti_air": 1.4, "siege": 1.8, "flanker": 1.4, "volatile": 1.5,
    "suppress": 1.4, "pillage": 1.5, "mobile_spawn": 2.2,
    "pavise": 1.2, "ablative": 1.4,
    "vanguard": 1.3, "infiltrate": 1.6, "sortie": 0.8, "spore_step": 0.8, "camouflage": 1.0,
    "assembly": 1.0, "decoy": 0.8, "reactive": 1.0,
}
STRUCTURE_ABILITIES = {
    "artillery_barrage", "auto_foundry", "bribe_master", "command_aura",
    "hand_plus_1", "harvest_bonus", "heavy_armor", "orbital_drop_doctrine",
    "radar_array", "regen", "river_mastery", "scrap_reclaim", "shadow_ledger",
    "spore_harvest", "spore_nexus", "tactic_supply",
    "pulse_scan", "tech_cache", "tech_source", "spore_relay", "free_doctrine",
    "river_landing", "signing_bonus", "resin_rebate", "pavise", "heliport", "airbridge",
}
FACILITIES = {"airbase", "collector", "college", "firebase", "intel", "lab",
              "market", "outpost", "silo", "wormhole"}
TIMINGS = {"counter", "pre_combat", "action_op", "action_or_pre", "post_roll", "any_stack"}
TECH_STATS = {"attack", "defense", "hp", "stealth", "recon", "transport_capacity"}
EFFECTS = {
    "add_attack_dice", "add_defense_and_cancel", "add_defense_dice", "air_strike",
    "bonus_fate", "bounty_on_win", "cancel_and_fate", "cancel_and_heal",
    "cancel_hits", "counter_top", "damage_both_front", "defoliate_barrage",
    "hijack_top", "reanimate_husk", "rebirth_reinforce", "reinforce_squad",
    "salvage_hero", "salvage_unit", "silence_fate", "sniper_strike", "supply_drop",
    "terraform_combat", "weather_amber", "weather_ion", "weather_squall", "withdraw_army",
}


def load_index(path, key):
    rows = json.loads(path.read_text(encoding="utf-8"))[key]
    if not isinstance(rows, list) or not rows:
        raise ValueError(f"{path.name}: expected a nonempty {key} list")
    index = {}
    for i, row in enumerate(rows):
        identifier = row.get("id") if isinstance(row, dict) else None
        if not isinstance(identifier, str) or not identifier.strip():
            raise ValueError(f"{path.name}: invalid id at {key}[{i}]")
        if identifier in index:
            raise ValueError(f"{path.name}: duplicate id {identifier}")
        index[identifier] = row
    return index


def valid_count(value, minimum=0):
    return type(value) is int and value >= minimum


def validate_card(card, factions):
    kind = card["card_type"]
    if not isinstance(card.get("name"), str) or not card["name"].strip():
        raise ValueError("missing card name")
    if card["rarity"] not in ("common", "uncommon", "rare", "epic"):
        raise ValueError(f"unknown rarity {card['rarity']}")
    if kind not in (*TROOPS, "hq", "facility", "event", "tactic", "tech"):
        raise ValueError(f"unknown card type {kind}")
    if card["faction"] not in factions and card["faction"] != "neutral":
        raise ValueError(f"unknown faction {card['faction']}")
    gold = card.get("coalition_factions", [])
    if not isinstance(gold, list) or (gold and (len(gold) != 2 or len(set(gold)) != 2
            or not set(gold) <= factions.keys() or card["faction"] not in gold)):
        raise ValueError(f"invalid coalition {gold}")
    tier_limit = 2 if gold or card["faction"] == "neutral" else 3
    if not valid_count(card["tier"], 1) or card["tier"] > tier_limit:
        raise ValueError(f"invalid tier {card['tier']}")
    if not isinstance(card["unique"], bool):
        raise ValueError("invalid unique flag")
    if not valid_count(card["deck_points"], 0 if kind == "hq" else 1):
        raise ValueError("invalid deck_points")
    cost = card["cost"]
    if not isinstance(cost, dict) or cost.keys() != set(RESOURCES) or not all(map(valid_count, cost.values())):
        raise ValueError(f"invalid resource cost {cost}")
    if kind in (*TROOPS, "hq", "facility"):
        for stat in ("attack", "defense", "hp", "move", "range", "stealth", "recon"):
            if not valid_count(card[stat], 1 if stat == "hp" else 0):
                raise ValueError(f"invalid {stat}")
        for stat in ("fate", "supply_range", "transport_capacity"):
            if not valid_count(card.get(stat, 0)):
                raise ValueError(f"invalid {stat}")
    if kind == "facility" and card["facility_kind"] not in FACILITIES:
        raise ValueError(f"unknown facility {card['facility_kind']}")
    if kind == "event" and card["timing"] not in TIMINGS:
        raise ValueError(f"unknown timing {card['timing']}")
    if kind in ("event", "tactic"):
        effect = card["effect"]
        if effect["type"] not in EFFECTS:
            raise ValueError(f"unknown effect {effect['type']}")
        resources = effect.get("resources", {})
        if not resources.keys() <= set(RESOURCES) or not all(map(valid_count, resources.values())):
            raise ValueError(f"invalid resource effect {resources}")
    if kind == "tech":
        for stat, value in card["bonuses"].items():
            if stat != "abilities" and (stat not in TECH_STATS or type(value) is not int):
                raise ValueError(f"invalid tech bonus {stat}={value}")
    allowed = STRUCTURE_ABILITIES if kind in ("hq", "facility") else ABILITY_WEIGHTS.keys()
    for source in (card, card.get("bonuses", {}), card.get("effect", {}).get("token", {})):
        abilities = source.get("abilities", [])
        if not isinstance(abilities, list) or len(set(abilities)) != len(abilities):
            raise ValueError(f"invalid abilities {abilities}")
        unknown = set(abilities) - allowed
        if unknown:
            raise ValueError(f"unknown abilities {unknown}")


def validate_deck(deck, cards, factions, tutorial=False):
    """Mirror standard Wardeck limits. Scripted decks only need valid references."""
    selected = deck["factions"]
    primary = deck["primary_faction"]
    if (not isinstance(selected, list) or not 1 <= len(selected) <= 3
            or len(set(selected)) != len(selected) or not set(selected) <= factions.keys()
            or primary not in selected):
        raise ValueError(f"invalid coalition {selected} for {primary}")
    hq = cards[deck["hq_id"]]
    if hq["card_type"] != "hq" or hq["faction"] != primary:
        raise ValueError(f"invalid HQ {hq['id']} for {primary}")
    counts = Counter()
    for entry in deck["cards"]:
        cid = entry["id"]
        if not valid_count(entry["count"], 1) or not valid_count(entry.get("foil_count", 0)):
            raise ValueError(f"invalid count for {cid}")
        if entry.get("foil_count", 0) > entry["count"]:
            raise ValueError(f"too many foil copies of {cid}")
        counts[cid] += entry["count"]
    points = 0
    for cid, count in counts.items():
        card = cards[cid]
        if card["card_type"] == "hq":
            raise ValueError(f"HQ {cid} in main deck")
        if tutorial:
            continue
        if count > (1 if card["unique"] else 3):
            raise ValueError(f"too many copies of {cid} ({count})")
        faction = card["faction"]
        required = card.get("coalition_factions") or [faction]
        if faction != "neutral" and not set(required).issubset(selected):
            raise ValueError(f"{cid} requires {required}")
        if card["tier"] == 3 and (len(selected) == 3 or faction != primary):
            raise ValueError(f"Tier III {cid} is illegal for {selected}")
        points += card["deck_points"] * count
    budget = deck.get("budget", 200)
    if not tutorial:
        if not 30 <= sum(counts.values()) <= 45:
            raise ValueError(f"expected 30–45 cards, found {sum(counts.values())}")
        if budget not in (150, 200, 250) or points > budget:
            raise ValueError(f"invalid budget or points ({points}/{budget})")
    return counts, points


def validate_tutorial(data, cards, factions):
    player, _ = validate_deck(data["player_deck"], cards, factions, tutorial=True)
    enemy, _ = validate_deck(data["enemy_deck"], cards, factions, tutorial=True)

    def check_refs(node, available):
        if isinstance(node, list):
            for entry in node:
                check_refs(entry, available)
        elif isinstance(node, dict):
            if "card_id" in node and node["card_id"] not in available:
                raise ValueError(f"unavailable scripted card {node['card_id']}")
            for value in node.values():
                check_refs(value, available)

    # Map enclaves define their own pieces. Initial armies use catalog cards.
    for army in data.get("initial_armies", []):
        if cards[army["card_id"]]["card_type"] not in TROOPS:
            raise ValueError(f"invalid initial army {army['card_id']}")
    check_refs(data["steps"], player)
    check_refs(data["enemy_script"], enemy)


def hq_economy(abilities):
    """Standard starting stocks and recurring HQ income in RESOURCES order."""
    if "auto_foundry" in abilities:
        return (2, 4, 3, 2), (1, 2, 1, 1)
    if "spore_harvest" in abilities:
        return (3, 2, 3, 3), (1, 1, 1, 2)
    if "command_aura" in abilities:
        return (3, 3, 2, 3), (1, 1, 1, 2)
    return (3, 3, 3, 2), (1, 1, 2, 1)


def opening_chance(counts, cards, hits):
    """Chance to draw one or more of the specified non-FOB copies in the opening hand."""
    total = sum(counts.values())
    bases = sum(n for cid, n in counts.items()
                if cards[cid]["card_type"] == "facility" and cards[cid].get("facility_kind") in ("firebase", "outpost"))
    # MatchEngine only sets bases aside if a complete hand can still be drawn.
    pool = total - bases if total - bases >= OPENING_HAND else total
    draws = min(OPENING_HAND, pool)
    return 1 - comb(pool - hits, draws) / comb(pool, draws)


def deck_economy(counts, cards, abilities):
    stock, income = hq_economy(abilities)
    demand = tuple(sum(cards[c]["cost"][r] * n for c, n in counts.items()) for r in RESOURCES)
    affordable = sum(n for cid, n in counts.items() if cards[cid]["card_type"] in TROOPS
                     and all(cards[cid]["cost"][r] <= s for r, s in zip(RESOURCES, stock)))
    return demand, income, opening_chance(counts, cards, affordable)


def deck_report(deck, cards, factions):
    counts, points = validate_deck(deck, cards, factions)
    demand, income, chance = deck_economy(counts, cards, cards[deck["hq_id"]]["abilities"])
    # Compare shares because the deck totals and a single round differ in scale.
    total_cost, total_income = sum(demand), sum(income)
    gap, resource = (0, "none")
    if total_cost:
        gap, resource = max((d / total_cost - i / total_income, r)
                            for d, i, r in zip(demand, income, RESOURCES))
    return (f"  {deck['id']:25} {sum(counts.values())} cards  {points}/{deck.get('budget', 200)} pts"
            f"  {demand} vs {income}  {resource:8} {gap * 100:+5.1f} pp  {chance:7.3%}")


def unit_power_score(card):
    body = card["attack"] * 1.05 + card["defense"] * 0.95 + card["hp"] * 1.25
    # Value each transport slot as one movement point. Mobile Spawn also
    # grants a slot when no explicit capacity is printed.
    slots = max(card.get("transport_capacity", 0), int("mobile_spawn" in card.get("abilities", [])))
    utility = ((card["move"] + slots) * 0.55 + max(0, card["range"] - 1) * 1.15
               + card["stealth"] * 0.45 + max(0, card["recon"] - 2) * 0.45
               + card.get("supply_range", 0) * 1.10)
    abilities = sum(ABILITY_WEIGHTS[a] for a in card.get("abilities", []))
    # Tier III units grant a critical hit or counter, capped at two per side.
    if card["card_type"] == "hero":
        innate = card.get("fate", 0) * 1.35
    else:
        innate = 3.5 if card["tier"] == 3 else 0
    return body + utility + abilities + innate


def effective_cost(card):
    # One order plus printed resource costs.
    # Resource scarcity depends on the HQ and deck, so no global premium.
    return 1 + sum(card["cost"].values())


def report_balance(cards):
    groups = defaultdict(list)
    for card in cards.values():
        if card["card_type"] in TROOPS:
            score = unit_power_score(card)
            groups[card["card_type"], card["tier"]].append(
                (card, score / effective_cost(card), score / card["deck_points"]))
    print("\nHeuristic troop scores per deployment cost and per deck point (medians)")
    flags = []
    by_faction = defaultdict(list)
    for (kind, tier), rows in sorted(groups.items()):
        cost = median(row[1] for row in rows)
        points = median(row[2] for row in rows)
        print(f"  T{tier} {kind:4}  n={len(rows):2}  cost {cost:.2f}  points {points:.2f}")
        for card, per_cost, per_point in rows:
            faction = "gold" if card.get("coalition_factions") else card["faction"]
            deviations = (per_cost / cost - 1, per_point / points - 1)
            by_faction[faction].append(deviations)
            if len(rows) >= 3 and max(map(abs, deviations)) > TOLERANCE:
                flags.append((card["id"], *deviations))
    print("\nMean difference from same-type, same-tier medians")
    for faction, values in sorted(by_faction.items()):
        cost, points = map(mean, zip(*values))
        print(f"  {faction:10}  cost {cost:+6.1%}  points {points:+6.1%}")
    print(f"\nAdvisory only: {len(flags)} cards over {TOLERANCE:.0%} from either median")
    for cid, cost, points in sorted(flags):
        print(f"  {cid:28}  cost {cost:+6.1%}  points {points:+6.1%}")


def main(root=ROOT):
    data = root / "data"
    label = "catalog"
    try:
        factions = load_index(data / "factions.json", "factions")
        cards = load_index(data / "cards.json", "cards")
        for label, card in cards.items():
            validate_card(card, factions)
        reports = []
        for path, key in ((data / "starter_decks.json", "starter_decks"),
                          (root / "tools/simulation_roster.json", "decks")):
            label = path.name
            for label, deck in load_index(path, key).items():
                reports.append(deck_report(deck, cards, factions))
        tutorials = sorted(data.glob("tutorial_*.json"))
        for path in tutorials:
            label = path.name
            validate_tutorial(json.loads(path.read_text(encoding="utf-8")), cards, factions)
    except KeyError as exc:
        print(f"ERROR {label}: unknown reference or missing field {exc}", file=sys.stderr)
        return 1
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        print(f"ERROR {label}: {exc}", file=sys.stderr)
        return 1

    print(f"PASS: {len(cards)} cards, {len(reports)} standard decks and {len(tutorials)} tutorials")
    print(f"\nPrinted deck costs vs base HQ income per round ({', '.join(RESOURCES)})")
    print("Largest excess of deck cost share over income share in percentage points (pp).")
    print("Final column: chance of a unit or hero affordable from starting resources in the opening six, before bids.")
    print(*reports, sep="\n")
    report_balance(cards)
    return 0


if __name__ == "__main__":
    sys.exit(main())
