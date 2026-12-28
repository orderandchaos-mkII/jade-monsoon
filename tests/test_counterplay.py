"""Reproducibility and scoring for the manual faction balance checks."""

import json
import unittest
from collections import Counter, defaultdict
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from tools import counterplay as field


class CounterplayTests(unittest.TestCase):
    def test_web_playbook_is_a_legal_counterplay_field(self):
        decks = json.loads((Path(field.__file__).parent / "playbook.json").read_bytes())
        field.check_field(decks)
        featured = [d["primary_faction"] for d in decks if d.get("guide")]
        self.assertCountEqual(featured, self.factions.keys())

    def setUp(self):
        self.decks = field.faction_decks()
        self.cards, self.factions = field.league.catalog()

    def test_every_faction_has_the_same_six_roles_and_its_own_support(self):
        field.check_field(self.decks)
        roles = defaultdict(set)
        support = defaultdict(set)
        for deck in self.decks:
            faction = deck["primary_faction"]
            self.assertEqual(deck["factions"], [faction])
            counts, _ = field.league.validate_deck(deck, self.cards, self.factions)
            self.assertTrue(all(self.cards[c]["faction"] == faction for c in counts))
            self.assertEqual(sum(counts.values()), 36)
            units = [self.cards[c] for c in counts.elements() if self.cards[c]["card_type"] == "unit"]
            self.assertEqual(len(units), 20)
            if deck["style"] == "Balanced":
                self.assertTrue(any("anti_air" in c["abilities"] for c in units))
                self.assertTrue(any("siege" in c["abilities"] for c in units))
                self.assertTrue(any(c["range"] >= 4 for c in units))
                self.assertTrue(any(c["move"] >= 3 for c in units))
            roles[faction].add(deck["style"])
            non_units = frozenset((k, v) for k, v in counts.items() if self.cards[k]["card_type"] != "unit")
            support[faction].add((deck["hq_id"], non_units))
        self.assertEqual(set(roles), set(self.factions))
        self.assertEqual(len(self.decks), 30)
        for faction in self.factions:
            self.assertEqual(roles[faction], {"Balanced", "Battery", "Grove rush", "Flank", "Blockade", "Siege"})
            self.assertEqual(len(support[faction]), 1)

    def test_openings_use_joint_costs_and_ignore_future_income(self):
        def good(a, b, hq="riv_hq"):
            stock = field.hq_economy(self.cards[hq]["abilities"])[0]
            return field.opening_type([a, b] + ["riv_event_airdrop"] * 4, stock, self.cards) == "two_orders"

        self.assertTrue(good("riv_collector", "riv_pbr_skiff"))
        self.assertTrue(good("riv_grunts", "riv_pbr_skiff"))
        self.assertTrue(good("riv_pbr_skiff", "riv_hero_nguyen"))
        self.assertFalse(good("riv_grunts", "riv_grunts"))
        self.assertFalse(good("riv_collector", "riv_collector"))
        self.assertFalse(good("rus_rivet_guard", "rus_rivet_guard"))
        self.assertTrue(good("rus_rivet_guard", "rus_rivet_guard", "rus_hq"))
        stock = field.hq_economy([])[0]
        hand = ["riv_collector", "riv_pbr_skiff", "riv_grunts"] + ["riv_event_airdrop"] * 3
        self.assertEqual(field.opening_type(hand, stock, self.cards), "collector_and_reserve")
        self.assertEqual(field.opening_type(hand[::-1], stock, self.cards), "collector_and_reserve")
        hand[1] = "riv_grunts"
        self.assertEqual(field.opening_type(hand, stock, self.cards), "limited")

    def test_report_counts_a_deck_in_either_seat_and_excludes_its_own_style_from_ranking(self):
        decks = [self.decks[i] for i in (6, 7, 0, 2)]
        strong = ["riv_collector", "riv_pbr_skiff"] + ["riv_event_airdrop"] * 4
        weak = ["riv_grunts"] * 2 + ["riv_event_airdrop"] * 4
        results = [
            {"left": 1, "right": 0, "winner": 1, "opening": [weak, strong]},
            {"left": 0, "right": 1, "winner": 1, "opening": [weak, strong]},
            {"left": 2, "right": 0, "winner": 1, "opening": [weak, strong]},
            {"left": 3, "right": 0, "winner": 0, "opening": [weak, strong]},
        ]
        summary = field.report(decks, results)
        battery = summary["decks"][decks[0]["name"]]["against"]["Battery"]
        self.assertEqual(battery["opening"]["two_orders"], field.rate(1, 1))
        self.assertEqual(battery["opening"]["limited"], field.rate(0, 1))
        self.assertEqual(battery["opening"]["collector_and_reserve"], field.rate(0, 0))
        self.assertEqual(battery["elsewhere"], field.rate(1, 2))
        self.assertEqual(summary["strategies"]["Balanced"]["other_styles"], field.rate(1, 3))
        self.assertIsNone(summary["decks"][decks[2]["name"]]["against"]["Battery"]["win_pct"])

    def test_challengers_are_chosen_without_holdout_results(self):
        decks = [self.decks[i] for i in (1, 2, 3, 7)]

        def field_results(winner):
            # The two Solari alternatives exchange places against both batteries.
            games = []
            for i in (1, 2):
                for j in (0, 3):
                    games.append(dict(left=i, right=j, winner=int(i != winner)))
            games.extend([dict(left=0, right=3, winner=0), dict(left=1, right=2, winner=0)])
            return field.report(decks, games)

        checks = field.confirm(field_results(1), field_results(2))
        for group, target, count in (("strategies", "Battery", 2), ("decks", decks[3]["name"], 1)):
            choices = checks[group][target]["challengers"]
            self.assertEqual(set(choices), {"solari"})
            self.assertEqual(choices["solari"]["deck"], decks[1]["name"])
            self.assertEqual(choices["solari"]["screen"], field.rate(count, count))
            self.assertEqual(choices["solari"]["held_out"], field.rate(0, count))
            self.assertEqual(choices["solari"]["elsewhere"], field.rate(1, 3 - count))

    def test_each_set_uses_new_seeds_and_preserves_mirrored_deals(self):
        played = []

        def run(args, _parser, _started):
            jobs = field.league.Schedule(2, args.rounds, args.seed, args.maps, args.players, args.mirrored)
            args.output.mkdir()
            with (args.output / "matches.jsonl").open("w") as f:
                for job in jobs:
                    played.append(tuple(job[1:]))
                    f.write(json.dumps(dict(left=job[3], right=job[4], winner=0)) + "\n")

        with TemporaryDirectory() as folder:
            root = Path(folder)
            file = root / "custom.json"
            file.write_text(json.dumps(self.decks[1:3]))
            cli = ["counterplay", str(root / "out"), "--roster", str(file), "--sets", "2",
                   "--holdout", "1", "--godot", "fake"]
            with patch("sys.argv", cli), patch.object(field.league, "run_tournament", run), redirect_stdout(StringIO()):
                field.main()
            result = json.loads((root / "out/counterplay.json").read_bytes())
        self.assertEqual(result["games"], 12)
        chosen = result["confirmation"]["strategies"]["Battery"]["challengers"]["solari"]
        self.assertEqual(chosen["held_out"], field.rate(3, 6))
        self.assertIsNone(chosen["elsewhere"]["win_pct"])
        self.assertEqual(Counter(job[0] for job in played), {m: 4 for m in field.league.MAPS})
        self.assertEqual(len({job[1] for job in played}), 6)
        for a, b in zip(played[::2], played[1::2]):
            self.assertEqual(a[:2], b[:2])
            self.assertEqual(a[2:4], b[3:1:-1])
