"""Offline checks for the catalog validator and its advisory balance report."""

import json
import unittest
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory

from tools import lint_cards as lint


class CardLintTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        data = lint.ROOT / "data"
        cls.cards = lint.load_index(data / "cards.json", "cards")
        cls.factions = lint.load_index(data / "factions.json", "factions")
        cls.deck = lint.load_index(data / "starter_decks.json", "starter_decks")["starter_riverine_mono"]

    def test_advisories_do_not_fail_the_command(self):
        with redirect_stdout(StringIO()) as output:
            self.assertEqual(lint.main(), 0)
        self.assertIn("Advisory only", output.getvalue())

    def test_opening_drop_chance_matches_the_architect(self):
        counts, _ = lint.validate_deck(self.deck, self.cards, self.factions)
        self.assertAlmostEqual(lint.opening_chance(counts, self.cards, 2), 0.3447580645)
        self.assertEqual(lint.opening_chance(counts, self.cards, 0), 0)
        small = {"riv_outpost": 2, "riv_grunts": 4, "riv_event_airdrop": 1}
        self.assertAlmostEqual(lint.opening_chance(small, self.cards, 1), 6 / 7)

    def test_duplicate_ids_and_missing_references_fail_cleanly(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            data = root / "data"
            data.mkdir()
            (data / "factions.json").write_text(json.dumps({"factions": list(self.factions.values())}))
            cards = [self.cards["riv_hq"], self.cards["riv_grunts"]]
            deck = dict(self.deck, cards=[{"id": "missing_card", "count": 1}])
            (data / "starter_decks.json").write_text(json.dumps({"starter_decks": [deck]}))
            for rows, error in [(cards * 2, "duplicate id"), (cards, "missing_card")]:
                (data / "cards.json").write_text(json.dumps({"cards": rows}))
                with redirect_stderr(StringIO()) as output:
                    self.assertEqual(lint.main(root), 1)
                self.assertIn(error, output.getvalue())

    def test_invalid_costs_and_abilities(self):
        troop = self.cards["riv_grunts"]
        for field in ({"cost": dict(troop["cost"], resin=-1)}, {"abilities": ["typo"]}):
            with self.assertRaises(ValueError):
                lint.validate_card(dict(troop, **field), self.factions)
        with self.assertRaises(ValueError):
            lint.validate_card(dict(self.cards["riv_hq"], abilities=["airlift"]), self.factions)

    def test_budget_coalition_and_split_copy_limits(self):
        for extra, error in [({"budget": 150}, "budget"), ({"hq_id": "sol_hq"}, "HQ"),
                             ({"factions": ["riverine", "solari", "rusted"],
                               "cards": [{"id": "riv_spooky", "count": 1}]}, "Tier III"),
                             ({"cards": self.deck["cards"] + [{"id": "riv_grunts", "count": 1}]}, "copies")]:
            with self.assertRaisesRegex(ValueError, error):
                lint.validate_deck(dict(self.deck, **extra), self.cards, self.factions)

    def test_hq_income_and_opening_hand_without_replacement(self):
        # One affordable troop among seven eligible cards, plus two excluded FOBs.
        cost = dict.fromkeys(lint.RESOURCES, 0)
        cards = {
            "unit": {"card_type": "unit", "cost": dict(cost, resin=3)},
            "event": {"card_type": "event", "cost": dict(cost, juice=1)},
            "fob": {"card_type": "facility", "facility_kind": "outpost", "cost": dict(cost, alloy=2)},
        }
        counts = {"unit": 1, "event": 6, "fob": 2}
        demand, income, chance = lint.deck_economy(counts, cards, ["command_aura"])
        self.assertEqual(demand, (0, 4, 6, 3))
        self.assertEqual(income, (1, 1, 1, 2))
        self.assertAlmostEqual(chance, 6 / 7)
        self.assertEqual(lint.deck_economy(counts, cards, [])[2], 0)
        self.assertEqual(lint.hq_economy(["auto_foundry"]), ((2, 4, 3, 2), (1, 2, 1, 1)))
        self.assertEqual(lint.hq_economy(["spore_harvest"]), ((3, 2, 3, 3), (1, 1, 1, 2)))
