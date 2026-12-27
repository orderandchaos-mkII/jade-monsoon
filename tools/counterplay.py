"""Play a mirrored field of specialist and balanced decks against one another.

Reserve the last sets to test promising matchups on unseen deals.
The report keeps wins against each target separate from wins elsewhere.
"""

import argparse
import itertools
import json
import shutil
import time
from collections import Counter, defaultdict
from pathlib import Path

if __package__:
    from . import deck_league as league
    from .lint_cards import RESOURCES, TROOPS, hq_economy
else:
    import deck_league as league
    from lint_cards import RESOURCES, TROOPS, hq_economy


def faction_decks():
    """Keep HQ, economy and support fixed across the six lists for each faction."""
    families = json.loads(Path(__file__).with_name("counter_decks.json").read_bytes())
    decks = []
    for family in families:
        faction = family["faction"]
        for entry in family["decks"]:
            cards = list(family["support"].items()) + list(entry["units"].items())
            decks.append({
                "id": f"counter_{faction}_{entry['style'].lower().replace(' ', '_')}",
                "name": entry["name"], "style": entry["style"],
                "primary_faction": faction, "factions": [faction], "hq_id": family["hq"],
                "cards": [{"id": cid, "count": count} for cid, count in cards],
            })
    return decks


def check_field(decks):
    league.check_roster(decks)
    if any(not d["name"].strip() or not isinstance(d.get("style"), str) or not d["style"].strip()
           for d in decks):
        raise ValueError("Give each deck a name and a strategy in its style field.")
    if len({d["name"] for d in decks}) != len(decks):
        raise ValueError("Deck names must be distinct.")
    if len({d["style"] for d in decks}) < 2:
        raise ValueError("Provide at least two strategies.")


OPENINGS = ("limited", "two_orders", "collector_and_reserve")


def opening_type(hand, stock, cards):
    """Classify the opening six before bidding. Count only known, jointly affordable plays."""
    bodies = sum(cards[c]["card_type"] in TROOPS for c in hand)
    result = "limited"
    # Consider actual copies. Two copies of the same card can both be deployed.
    for left, right in itertools.combinations(hand, 2):
        a, b = cards[left], cards[right]
        if a["card_type"] not in TROOPS:
            a, b = b, a
        if a["card_type"] not in TROOPS:
            continue
        if b["card_type"] not in TROOPS and b.get("facility_kind") != "collector":
            continue
        if all(a["cost"][k] + b["cost"][k] <= n for k, n in zip(RESOURCES, stock)):
            if bodies >= 2 and b.get("facility_kind") == "collector":
                return "collector_and_reserve"
            result = "two_orders"
    return result


def rate(wins, games):
    return {"wins": wins, "games": games, "win_pct": round(100 * wins / games, 2) if games else None}


def record(counts):
    return rate(counts["wins"], counts["games"])


def report(decks, games):
    cards, _ = league.catalog()
    stocks = [hq_economy(cards[d["hq_id"]]["abilities"])[0] for d in decks]
    styles = sorted({d["style"] for d in decks})
    vs_style = defaultdict(Counter)
    vs_deck = defaultdict(Counter)
    totals = defaultdict(Counter)
    openings = defaultdict(Counter)
    n = 0
    for r in games:
        n += 1
        seats = (r["left"], r["right"])
        for seat, i in enumerate(seats):
            j = seats[1 - seat]
            source, target = decks[i]["style"], decks[j]["style"]
            w = int(seat == r["winner"])
            vs_deck[i, j].update(games=1, wins=w)
            vs_style[i, target].update(games=1, wins=w)
            totals[i].update(games=1, wins=w)
            if source == "Balanced":
                draw = opening_type(r["opening"][seat], stocks[i], cards)
                openings[i, target, draw].update(games=1, wins=w)

    result = {"games": n, "strategies": {}, "decks": {}}
    for style in styles:
        members = [i for i, d in enumerate(decks) if d["style"] == style]
        matchups = {s: sum((vs_style[i, s] for i in members), Counter()) for s in styles if s != style}
        result["strategies"][style] = {
            "other_styles": record(sum(matchups.values(), Counter())),
            "against": {s: record(v) for s, v in matchups.items()},
        }
    for i, deck in enumerate(decks):
        target_rates = {}
        for s in styles:
            counts = vs_style[i, s]
            target_rates[s] = {**record(counts), "elsewhere": record(totals[i] - counts)}
            if deck["style"] == "Balanced":
                target_rates[s]["opening"] = {name: record(openings[i, s, name]) for name in OPENINGS}
        result["decks"][deck["name"]] = {
            "style": deck["style"], "faction": deck["primary_faction"], "overall": record(totals[i]),
            "against": target_rates,
            "opponents": {d["name"]: record(vs_deck[i, j]) for j, d in enumerate(decks) if j != i},
        }
    return result


def confirm(screen, held_out):
    """Pick one challenger per faction from the screen, then score those same lists."""
    def matchup(deck, group, target):
        if group == "strategies":
            line = deck["against"][target]
            return {k: line[k] for k in ("wins", "games", "win_pct")}, line["elsewhere"]
        line = deck["opponents"][target]
        total = deck["overall"]
        return line, rate(total["wins"] - line["wins"], total["games"] - line["games"])

    result = {}
    for group, ranking in (("strategies", "other_styles"), ("decks", "overall")):
        targets = {}
        for target, stats in screen[group].items():
            style = target if group == "strategies" else stats["style"]
            choices = {}
            for name, deck in screen["decks"].items():
                if deck["style"] == style:
                    continue
                line, rest = matchup(deck, group, target)
                if not line["games"]:
                    continue
                # Prefer a specialist over a generalist in a tie. In a complete
                # round robin all eligible lists face the same number of games.
                rank = (line["wins"], -rest["wins"], name)
                faction = deck["faction"]
                if faction not in choices or rank > choices[faction]:
                    choices[faction] = rank
            challengers = {}
            for faction, (_, _, name) in choices.items():
                before, _ = matchup(screen["decks"][name], group, target)
                against, other = matchup(held_out["decks"][name], group, target)
                challengers[faction] = dict(deck=name, screen=before, held_out=against, elsewhere=other)
            targets[target] = dict(screen=stats[ranking], held_out=held_out[group][target][ranking],
                                   challengers=challengers)
        result[group] = targets
    return result


def play_field(args, parser):
    decks = json.loads(args.roster.read_bytes()) if args.roster else faction_decks()
    check_field(decks)
    root = args.output
    # The league validates seeds and every result on resume. Allocate disjoint
    # seed intervals for complete round robins so no mirrored deal is repeated.
    runs = []
    size = len(decks)
    stride = size * (size - 1) * len(league.MAPS)
    if args.seed < 0 or args.seed + stride * args.sets > 2**53:
        parser.error("Choose a nonnegative seed that fits all sets in 53 bits.")
    root.mkdir(parents=True, exist_ok=True)
    roster = root / "roster.json"
    if roster.exists():
        if json.loads(roster.read_bytes()) != decks:
            parser.error("The decks changed. Use a fresh folder.")
    else:
        if any(root.iterdir()):
            parser.error("Use a dedicated empty folder.")
        with roster.open("x", encoding="utf-8") as f:
            json.dump(decks, f, ensure_ascii=False)
    for index in range(args.sets):
        seed = args.seed + index * stride
        folder = root / f"set-{index:03}"
        play = argparse.Namespace(
            output=folder, seed=seed, roster=roster, rounds=size - 1, maps="all", players=args.players,
            workers=args.workers, batch=args.batch, godot=args.godot, mirrored=True, record_cards=True,
            sweep=None, pairs=None, varied=False, minutes=0, stall_seconds=600,
        )
        league.run_tournament(play, parser, time.monotonic())
        runs.append(folder / "matches.jsonl")

    def games(paths):
        for path in paths:
            with path.open("rb") as file:
                yield from map(json.loads, file)

    summary = report(decks, games(runs))
    if summary["games"] != stride * args.sets:
        raise ValueError("Incomplete counterplay field.")
    summary.update(players=args.players, seed=args.seed, sets=args.sets)
    if args.holdout:
        split = args.sets - args.holdout
        screen = report(decks, games(runs[:split]))
        held_out = report(decks, games(runs[split:]))
        summary["confirmation"] = dict(screen_sets=split, held_out_sets=args.holdout,
                                       **confirm(screen, held_out))
    league.write_summary(root / "counterplay.json", summary)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--roster", type=Path, help="Custom deck league JSON with name and style per deck")
    parser.add_argument("--seed", type=int, default=81100000)
    parser.add_argument("--sets", type=int, default=1, help="Complete round robins, each with fresh deals")
    parser.add_argument("--holdout", type=int, default=0, help="Reserve this many final sets to test challengers")
    parser.add_argument("--players", choices=("heuristic", "neural"), default="heuristic")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--batch", type=int, default=24)
    parser.add_argument("--godot", default=shutil.which("godot"))
    args = parser.parse_args()
    if not args.godot or min(args.sets, args.workers, args.batch) < 1:
        parser.error("Godot and positive counts are required.")
    if not 0 <= args.holdout < args.sets:
        parser.error("Leave at least one set to choose challengers. The holdout must be nonnegative.")
    try:
        result = play_field(args, parser)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    print(f"{result['games']:,} games with {args.players} players. Wins against other strategies")
    for name, stats in result["strategies"].items():
        t = stats["other_styles"]
        print(f"{name:16s} {t['wins']:6d}/{t['games']:<6d} {t['win_pct']:5.1f}%")


if __name__ == "__main__":
    main()
