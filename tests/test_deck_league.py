"""Offline coverage and restart checks for the headless tournament."""

import io
import itertools
import json
import threading
import unittest
from collections import Counter
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from tools import deck_league as league


class DeckLeagueTests(unittest.TestCase):
    def test_legal_coverage_and_opening_curve(self):
        decks = league.make_roster(1, 4132100)
        cards, _ = league.catalog()
        self.assertEqual(len(decks), 344)
        self.assertEqual(league.check_roster(decks), len(cards))
        generated = decks[14:]
        for style in league.STYLES:
            selected = [d for d in generated if d["style"] == style]
            self.assertEqual(len({tuple(d["factions"]) for d in selected}), 55)
            self.assertEqual(len({d["hq_id"] for d in selected}), 15)
        for deck in generated:
            self.assertTrue(any(league.matches_style(cards[c["id"]], deck["style"]) for c in deck["cards"]))
            units = [cards[c["id"]] for c in deck["cards"] for _ in range(c["count"])
                     if cards[c["id"]]["card_type"] == "unit"]
            self.assertEqual(len(units), 18)
            self.assertGreaterEqual(sum(c["deck_points"] <= 5 for c in units), 7)
            self.assertTrue(set(deck["factions"]) <= {u["faction"] for u in units})

    def test_duplicate_decks_cannot_inflate_coverage(self):
        deck = league.make_roster(0, 123)[0]
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            league.check_roster([deck, {**deck, "name": "Renamed", "cards": deck["cards"][::-1]}])
        with self.assertRaisesRegex(ValueError, "hq_foil"):
            league.check_roster([{**deck, "hq_foil": 1}, deck])

    def test_varied_roster_covers_all_sizes_and_preserves_the_opening_curve(self):
        decks = league.make_roster(1, 739002, varied=True)
        cards, _ = league.catalog()
        self.assertEqual(league.check_roster(decks), len(cards))
        sizes = Counter()
        for deck in decks[14:]:
            pool = [cards[c["id"]] for c in deck["cards"] for _ in range(c["count"])]
            self.assertTrue(any(league.matches_style(c, deck["style"]) for c in pool))
            sizes[len(pool)] += 1
            cheap = [c for c in pool if c["card_type"] == "unit" and c["deck_points"] <= 5]
            self.assertGreaterEqual(len(cheap), len(pool) // 5)
            self.assertTrue(set(deck["factions"]) <= {c["faction"] for c in cheap})
        self.assertEqual(set(sizes), set(range(30, 46)))
        self.assertLessEqual(max(sizes.values()) - min(sizes.values()), 1)

    def test_every_pair_once_at_full_rotation(self):
        for deck_count in (2, 14, 24):
            games = list(league.Schedule(deck_count, deck_count - 1, 93, "rotate", "heuristic", False))
            pairs = {tuple(sorted(g[3:5])) for g in games}
            self.assertEqual(len(pairs), len(games))
            self.assertEqual(pairs, set(itertools.combinations(range(deck_count), 2)))
            left = Counter(g[3] for g in games)
            self.assertTrue(all(abs(2 * left[i] - (deck_count - 1)) == 1 for i in range(deck_count)))

    def test_partial_schedules_give_every_deck_opponents_and_both_seats(self):
        games = list(league.Schedule(344, 12, 415, "rotate", "mixed", False))
        self.assertEqual(games, list(league.Schedule(344, 12, 415, "rotate", "mixed", False)))
        self.assertEqual(len({g[2] for g in games}), len(games))
        counts = Counter((i, g[1]) for g in games for i in g[3:5])
        self.assertEqual(set(counts.values()), {4})
        for field in (lambda g: g[3], lambda g: g[3 + g[5]]):
            counts = Counter(field(g) for g in games)
            self.assertTrue(all(5 <= counts[n] <= 7 for n in range(344)))

    def test_mixed_plays_both_decks_and_seats_on_same_map_and_seed(self):
        games = list(league.Schedule(14, 1, 84, "all", "mixed", True))
        self.assertEqual(len(games), 7 * 3 * 4)
        for i in range(0, len(games), 4):
            group = games[i:i+4]
            self.assertEqual(len({tuple(g[1:3]) for g in group}), 1)
            a, b = group[0][3:5]
            self.assertEqual({(g[3 + g[5]], g[5]) for g in group}, {(a, 0), (b, 0), (a, 1), (b, 1)})

    def test_mixed_without_rematches_balances_controllers_per_map(self):
        for size in (14, 16, 344):
            for maps in ("rotate", "all", "standard"):
                jobs = list(league.Schedule(size, 12, 93, maps, "mixed", False))
                roles = Counter((g[1], g[3 + g[5]]) for g in jobs)
                self.assertEqual(len(roles), size * (1 if maps == "standard" else 3))
                self.assertEqual(set(roles.values()), {2 if maps == "rotate" else 6})
                self.assertEqual(sum(g[5] for g in jobs) * 2, len(jobs))

    def test_short_runs_sample_all_maps_and_cover_the_field(self):
        for rounds in (1, 2, 3, 4, 5, 7):
            jobs = league.Schedule(344, rounds, 93, "rotate", "heuristic", False)
            sequence = list(jobs.dispatch())
            self.assertEqual(sorted(sequence), list(jobs))
            first = sequence[:172]
            self.assertGreaterEqual(len({i for g in first for i in g[3:5]}), 336)
            counts = Counter(g[1] for g in first)
            self.assertEqual(len(counts), min(3, rounds))
            self.assertLessEqual(max(counts.values()) - min(counts.values()), 1)
        jobs = league.Schedule(14, 4, 43, "rotate", "mixed", True)
        self.assertEqual(sorted(jobs.dispatch()), list(jobs))

    def test_sweep_covers_each_dimension_without_repeating_matchups(self):
        cards, factions = league.catalog()
        args = cards, factions, league.STYLES, league.MAPS, 51000000
        games = league.deck_sweep.plan(*args, full=True)
        compact = league.deck_sweep.plan(*args)
        self.assertEqual(len(games), 330 * 331 // 2)
        self.assertEqual(len(compact), 3 * 96 * 97 // 2)
        self.assertEqual(games[:len(compact)], compact)
        identities = {tuple(sorted((a[:2], b[:2]))) for a, b in games}
        self.assertEqual(len(identities), len(games))
        blocks = league.deck_sweep.blocks(games, True, 1_000_000)
        self.assertEqual(blocks[-1], (18, 981_090, 18_910))
        self.assertEqual(sum(n for _, _, n in blocks), 1_000_000)
        self.assertEqual(len(league.deck_sweep.blocks(games, True, 1_471_635)), 27)
        with self.assertRaisesRegex(ValueError, "at most"):
            league.deck_sweep.blocks(games, True, 1_471_636)
        with self.assertRaisesRegex(ValueError, "at most"):
            league.deck_sweep.blocks(compact, False, len(compact) + 1)
        for game in games:
            for _, coalition, hq, size in game:
                self.assertEqual(cards[hq]["faction"], coalition[0])
                self.assertIn(size, range(30, 46))
        for board in range(3):
            matches = compact[board::3]
            for field, levels in ((lambda d: d[1], 55),
                                  (lambda d: (d[0], d[2]), 90),
                                  (lambda d: (d[0], d[3]), 96)):
                distinct = {tuple(sorted((field(a), field(b)))) for a, b in matches}
                self.assertEqual(len(distinct), levels * (levels + 1) // 2)

    @staticmethod
    def sample_pairs():
        cards, factions = league.catalog()
        f = next(iter(factions))
        heads = [k for k, c in cards.items() if c["card_type"] == "hq" and c["faction"] == f]
        # All six pairs among three preferences. Include HQ mirrors as
        # well as same-preference games with two different HQs.
        options = [(style, (f,), h, 30 + i) for i, (style, h) in enumerate(zip(league.STYLES, heads))]
        games = list(itertools.combinations_with_replacement(options, 2))
        a = options[0]
        games[0] = (a, (*a[:2], heads[1], 38))
        return games

    def test_hq_rotation_covers_every_map_once_including_mirrors(self):
        cards, _ = league.catalog()
        games = self.sample_pairs()
        covered = Counter()
        controlled = Counter()
        details = set()
        for i in range(27):
            group = league.deck_sweep.rotate(games, cards, i)
            self.assertEqual(len(group), 6 if i % 9 < 6 else 3)
            jobs = league.Schedule(2 * len(group), 1, 84, "sweep", "mixed", False)
            for j, (a, b) in enumerate(group):
                key = tuple(sorted((a[:3], b[:3])))
                covered[key, j % 3] += 1
                if key[0] != key[1]:
                    controlled[key, (a, b)[jobs[j][5]][:3]] += 1
                details.add(tuple(sorted((a, b))))
        self.assertEqual(set(covered.values()), {1})
        self.assertEqual(len(covered), 3 * 9 * 10 // 2)
        self.assertEqual(len(details), len(covered))
        self.assertEqual(len(controlled), 9 * 8)
        self.assertEqual(set(controlled.values()), {1, 2})

    def test_multi_block_resume_skips_verified_work_and_repairs_an_interruption(self):
        def simulate(_godot, _decks, jobs, _players, _deadline, write, *_args):
            for job in jobs:
                write(self.row(job))

        with TemporaryDirectory() as tmp, patch.object(league.deck_sweep, "plan", return_value=self.sample_pairs()), \
                patch.object(league.subprocess, "check_output", return_value="Godot test"), \
                patch.object(league, "run_batch", side_effect=simulate) as worker, redirect_stdout(io.StringIO()) as log:
            out = Path(tmp)
            args = ["league", tmp, "--sweep", "full", "--pairs", "9", "--godot", "test"]
            with patch("sys.argv", args):
                league.main()
                expected = json.loads((out / "summary.json").read_text())
                self.assertIn("This run completed 9 new games", log.getvalue())
                self.assertEqual(expected["games"], 9)
                self.assertEqual(expected["decks_played"], 18)
                self.assertEqual(expected["maps"], {m: 3 for m in league.MAPS})
                self.assertEqual(worker.call_count, 2)
                (out / "summary.json").write_text("{")
                with patch.object(league.deck_sweep, "rotate", side_effect=AssertionError):
                    league.main()
                self.assertIn("This run completed 0 new games", log.getvalue())
                self.assertEqual(worker.call_count, 2)
                self.assertEqual(json.loads((out / "summary.json").read_text()), expected)
                path = out / "block-01" / "matches.jsonl"
                path.write_bytes(path.read_bytes()[:-10])
                # With no time to visit either block, only unchanged counts
                # may be carried over to the top-level report.
                with patch("sys.argv", args + ["--minutes", "1"]), patch.object(league, "time") as clock:
                    clock.monotonic.side_effect = itertools.chain([0], itertools.repeat(61))
                    league.main()
                self.assertEqual(json.loads((out / "summary.json").read_text())["games"], 6)
                self.assertEqual(worker.call_count, 2)
                league.main()
                self.assertEqual(worker.call_count, 3)
                self.assertIn("This run completed 1 new game", log.getvalue())
                self.assertEqual(len(worker.call_args.args[2]), 1)
                self.assertEqual(json.loads((out / "summary.json").read_text()), expected)
                roster = out / "block-00" / "decks.json.gz"
                original = roster.read_bytes()
                roster.write_bytes(original[:-4])
                with patch("sys.argv", args + ["--minutes", "1"]), patch.object(league, "time") as clock:
                    clock.monotonic.side_effect = itertools.chain([0], itertools.repeat(61))
                    league.main()
                self.assertEqual(json.loads((out / "summary.json").read_text())["games"], 3)
                roster.write_bytes(original)
            decks = [d for archive in out.glob("*/decks.json.gz") for d in league.SweepRoster.load(archive.read_bytes())]
            self.assertEqual(len({d["id"] for d in decks}), 18)

    def test_single_roster_time_limit_includes_setup(self):
        for mode in (["--cycles", "0"], ["--sweep", "full"], ["--sweep", "full", "--pairs", "3"]):
            with self.subTest(mode=mode), TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()), \
                    patch.object(league.deck_sweep, "plan", return_value=self.sample_pairs()), \
                    patch.object(league.subprocess, "check_output", return_value="Godot test"), \
                    patch.object(league, "run_batch") as worker, \
                    patch.object(league, "time") as clock, \
                    patch("sys.argv", ["league", tmp, "--minutes", "1", "--godot", "test", *mode]):
                clock.monotonic.side_effect = itertools.chain([0], itertools.repeat(61))
                league.main()
                worker.assert_not_called()
                self.assertEqual(json.loads((Path(tmp) / "summary.json").read_text())["games"], 0)

    def test_worker_budget_ignores_clock_changes_and_includes_batch_setup(self):
        job = league.Schedule(2, 1, 32, "sweep", "heuristic", False)[0]
        with patch.object(league, "time") as clock, patch.object(league.subprocess, "Popen") as launch:
            clock.time.side_effect = AssertionError("Wall clock read during a timed tournament")
            clock.monotonic.return_value = 102.5
            proc = launch.return_value
            proc.stdout = io.StringIO("[PASS] Finished batch\n")

            def finish_at_deadline(timeout):
                clock.monotonic.return_value = 110.0
                return 0

            proc.wait.side_effect = finish_at_deadline
            args = ("godot", [{}, {}], [job], "heuristic", 110.0, self.fail, threading.Event())
            league.run_batch(*args)
            self.assertIn("--budget-seconds=7.5", launch.call_args.args[0])
            # The worker finished at the deadline. No launch for the next batch.
            league.run_batch(*args)
            launch.assert_called_once()

    def test_resume_after_interrupted_roster_before_manifest_was_filled(self):
        with TemporaryDirectory() as tmp, patch.object(league, "run_batch"), redirect_stdout(io.StringIO()), \
                patch.object(league.subprocess, "check_output", return_value="Godot test"), \
                patch("sys.argv", ["league", tmp, "--cycles", "0", "--godot", "test"]):
            out = Path(tmp)
            (out / "schedule.json").touch()
            (out / "decks.json").write_bytes(b'[{"')
            league.main()
            self.assertEqual(len(json.loads((out / "decks.json").read_bytes())), 14)
            self.assertIn("roster", json.loads((out / "schedule.json").read_bytes()))

    def test_sweep_distributes_maps_and_handles_mirrors(self):
        jobs = league.Schedule(24, 1, 12, "sweep", "mixed", False)
        self.assertEqual([i for job in jobs.dispatch() for i in job[3:5]], list(range(24)))
        self.assertEqual(Counter((g[1], g[5]) for g in jobs),
                         Counter({(m, p): 2 for m in league.MAPS for p in (0, 1)}))
        games = list(league.Schedule(24, 1, 12, "sweep", "mixed", True))
        self.assertEqual(len(games), 48)
        for i in range(0, len(games), 4):
            group = games[i:i + 4]
            self.assertEqual(len({tuple(g[1:3]) for g in group}), 1)
            self.assertEqual({(g[3 + g[5]], g[5]) for g in group},
                             set(itertools.product((i // 2, i // 2 + 1), (0, 1))))
        with self.assertRaisesRegex(ValueError, "one opponent"):
            league.Schedule(24, 2, 12, "sweep", "mixed", False)

    def test_archived_sweep_decks_round_trip(self):
        first = list(itertools.islice(league.sweep_decks(44313, False), 16))
        first[0]["name"] = "A, B\nC"
        roster = league.SweepRoster([json.dumps(d).encode() for d in first])
        saved = roster.save()
        self.assertEqual(list(league.SweepRoster.load(saved)), first)
        self.assertEqual(league.check_roster(roster), league.check_roster(first))
        self.assertEqual([job[1] for job in league.Schedule(16, 1, 44313, "sweep", "heuristic", False)],
                         list(league.MAPS) * 2 + ["blitz", "standard"])

    def test_million_game_schedule_and_worker_indices(self):
        jobs = league.Schedule(1994, 1003, 4132100, "rotate", "heuristic", False)
        self.assertEqual(len(jobs), 999991)
        batch = [jobs[i] for i in (0, 997, 999990)]
        payload, original = league.pack_batch(list(range(1994)), batch)
        self.assertLess(len(original), 6)
        self.assertEqual(payload["decks"], original)
        for packed, job in zip(payload["jobs"], batch):
            self.assertEqual([original[i] for i in packed[3:5]], job[3:5])
            self.assertEqual(packed[5], -1)
        with self.assertRaises(IndexError):
            jobs[len(jobs)]

    @staticmethod
    def row(job):
        keys = ("id", "map", "seed", "left", "right", "seat")
        return {**dict(zip(keys, job)), "win_type": "vp", "winner": 1, "r": 8, "steps": 210,
                "battles": [4, 5], "advances": [0, 1], "clears": [1, 2], "sieges": [0, 1], "vp": [4, 10]}

    def test_incomplete_stats_or_card_logs_cannot_count_as_finished(self):
        job = league.Schedule(4, 1, 84, "blitz", "heuristic", False)[0]
        row = self.row(job)
        for invalid in ({"r": 0}, {"battles": [1]}, {"advances": [2, 0]}, {"sieges": [0, 10]},
                        {"clears": [1, 6]}, {"vp": [True, False]}, {"steps": 10.0}):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                league.validate_result({**row, **invalid}, job)
        with self.assertRaisesRegex(ValueError, "opening"):
            league.validate_result(row, job, record_cards=True)
        row.update(opening=[list("abcdef"), list("abcdeg")], played=[[], []], undrawn=[[], ["f"]])
        league.validate_result(row, job, record_cards=True)
        row["played"][0].append(None)
        with self.assertRaisesRegex(ValueError, "played"):
            league.validate_result(row, job, record_cards=True)

    def test_resume_finds_missing_matches_and_rejects_duplicates(self):
        jobs = league.Schedule(4, 1, 84, "standard", "neural", True)
        rows = [self.row(jobs[i]) for i in (2, 0)]
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            path.write_text("".join(json.dumps(r) + "\n" for r in rows))
            self.assertEqual(league.read_results(path, jobs), bytearray([1, 0, 1, 0]))
            with path.open("a") as out:
                print(json.dumps(rows[0]), file=out)
            with self.assertRaisesRegex(ValueError, "repeated"):
                league.read_results(path, jobs)

    def test_restart_only_repairs_incomplete_final_line(self):
        jobs = league.Schedule(4, 1, 84, "standard", "mixed", True)
        line = json.dumps(self.row(jobs[1]))
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            for suffix in ("", "\n", '\n{"id":'):
                path.write_text(line + suffix)
                self.assertEqual(sum(league.read_results(path, jobs)), 1)
                self.assertEqual(path.read_text(), line + "\n")
            path.write_text(line + "\ncorrupt\n")
            with self.assertRaises(json.JSONDecodeError):
                league.read_results(path, jobs)
            path.write_text(json.dumps({**self.row(jobs[0]), "seed": 1}) + "\n")
            with self.assertRaisesRegex(ValueError, "schedule"):
                league.read_results(path, jobs)
            for value in (True, 1.0):
                path.write_text(json.dumps({**self.row(jobs[0]), "winner": value}) + "\n")
                with self.assertRaisesRegex(ValueError, "integer"):
                    league.read_results(path, jobs)

    def test_impossible_opening_is_rejected_before_recording_or_resuming(self):
        jobs = league.Schedule(2, 1, 84, "sweep", "neural", False)
        decks = [{"cards": [{"id": k, "count": 1} for k in "abcdef"]}] * 2
        row = self.row(jobs[0])
        row.update(opening=[list("abcdef"), list("abcdef")], played=[[], []], undrawn=[["b"], []])
        with self.assertRaisesRegex(ValueError, "match 0, seat 0, excess cards .*b"):
            league.validate_result(row, jobs[0], True, decks)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            path.write_text(json.dumps(row) + "\n")
            with self.assertRaisesRegex(ValueError, "Inconsistent"):
                league.read_results(path, jobs, True, decks)

    def test_silent_worker_cannot_block_cancellation(self):
        release = threading.Event()
        stop = threading.Event()

        def silent():
            stop.set()
            release.wait(3)
            yield "late result"

        try:
            self.assertEqual(list(league.worker_lines(silent(), stop, 0)), [])
        finally:
            release.set()

    def test_report_distinguishes_pairs_from_mirrored_legs(self):
        jobs = league.Schedule(14, 1, 104, "all", "mixed", True)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            path.write_text("".join(json.dumps(self.row(jobs[i])) + "\n" for i in range(13)))
            report = league.report(league.make_roster(0, 104), jobs, path)
            self.assertEqual(report["games"], 13)
            self.assertEqual(report["pairings"], 2)
            self.assertEqual(report["decks_played"], 4)
            self.assertEqual(sum(d["wins"] for d in report["decks"]), 13)
            self.assertEqual(sum(d["games"] for d in report["decks"]), 26)

    def test_matchup_counts_follow_the_pilot_across_mirrored_seats(self):
        decks = [{"style": "Range"}, {"style": "Siege"}]
        jobs = league.Schedule(2, 1, 104, "sweep", "mixed", True)
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            path.write_text("".join(json.dumps(self.row(job)) + "\n" for job in jobs))
            report = league.report(decks, jobs, path)
            self.assertEqual(set(report["matchups"]), {"blitz"})
            for pilot in ("neural", "heuristic"):
                stats = report["matchups"]["blitz"][pilot]
                self.assertEqual(stats["Range"]["Siege"], stats["Siege"]["Range"])
                self.assertEqual(stats["Range"]["Siege"],
                                 {"games": 2, "wins": 1, "left": 1, "battles": 9, "clears": 3, "advances": 1})
            # With identical styles and pilots both seats belong to a single cell.
            jobs = league.Schedule(2, 1, 104, "sweep", "neural", True)
            path.write_text("".join(json.dumps(self.row(job)) + "\n" for job in jobs))
            report = league.report([{}, {}], jobs, path)
            stats = report["matchups"]["blitz"]["neural"]["Other"]["Other"]
            self.assertEqual((stats["games"], stats["wins"]), (4, 2))

    def test_personality_duel_gives_both_pilots_each_deck_and_seat(self):
        jobs = league.Schedule(2, 1, 104, "all", "neural", True, different_styles=True)
        self.assertEqual(len(jobs), 12)
        rows = [dict(self.row(j), personality="warden", opponent_personality="blitz") for j in jobs]
        for board in league.MAPS:
            games = [g for g in rows if g["map"] == board]
            self.assertEqual(len({g["seed"] for g in games}), 1)
            self.assertEqual({(g[("left", "right")[g["seat"]]], g["seat"]) for g in games},
                             set(itertools.product(range(2), repeat=2)))
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "matches.jsonl"
            path.write_text("".join(json.dumps(r) + "\n" for r in rows))
            boards = league.report([{"name": "A"}, {"name": "B"}], jobs, path)["matchups"]
            for board in league.MAPS:
                self.assertEqual(set(boards[board]), {"warden", "blitz"})
                for pilot in boards[board].values():
                    totals = pilot["Other"]["Other"]
                    self.assertEqual((totals["games"], totals["left"], totals["wins"]), (4, 2, 2))

    def test_usage_distinguishes_cards_drawn_played_and_salvaged(self):
        decks = [{"cards": [{"id": k, "count": 2} for k in "abcd"]}] * 2
        row = {"seat": 1, "left": 0, "right": 1, "id": 19,
               "opening": [list("aabbcc"), list("aabbcc")], "undrawn": [["d", "d"], ["d"]],
               "played": [["a", "a"], ["d", "recovered"]]}
        usage = {}
        league.record_usage(usage, decks, "mixed", row)
        self.assertEqual(usage["heuristic"]["a"]["played"], 1)
        self.assertEqual(usage["heuristic"]["a"]["plays"], 2)
        self.assertEqual(usage["heuristic"]["d"]["drawn"], 0)
        self.assertEqual(usage["neural"]["d"]["drawn"], 1)
        self.assertEqual(usage["neural"]["d"]["opening"], 0)
        self.assertEqual(usage["neural"]["recovered"]["played"], 1)
        self.assertEqual(usage["neural"]["recovered"]["listed"], 0)
        row["undrawn"][1].append("a")
        with self.assertRaisesRegex(ValueError, "Inconsistent"):
            league.record_usage({}, decks, "mixed", row)

    def test_two_controllers_cannot_share_a_run(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "schedule.json"
            with league.locked_schedule(path):
                with self.assertRaisesRegex(ValueError, "Cannot lock"):
                    with league.locked_schedule(path):
                        self.fail("Concurrent writer")
            with league.locked_schedule(path) as f:
                self.assertEqual(f.read(), b"")


if __name__ == "__main__":
    unittest.main()
