"""Build legal Wardecks and play distinct pairings in parallel headless Godot workers.

Example from the repository root, after godot --headless --import
    python3 tools/deck_league.py ml/runs/screen --cycles 2 --rounds 12 --workers 4
Rerun the same command to resume. Worker count and time budget may change.
"""

import argparse
import copy
import gzip
import hashlib
import io
import itertools
import json
import math
import os
import queue
import random
import shutil
import subprocess
import tempfile
import threading
import time
from collections import Counter, deque
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
from contextlib import contextmanager
from pathlib import Path

if __package__:
    from . import deck_sweep
    from .lint_cards import load_index, validate_deck
else:
    import deck_sweep
    from lint_cards import load_index, validate_deck


ROOT = Path(__file__).resolve().parents[1]
MAPS = ("blitz", "standard", "campaign")
PERSONALITIES = ("strategist", "warden", "blitz", "random")
# Use different priorities within a fixed unit count and a playable opening curve.
STYLES = {
    "Siege": {"siege", "breakthrough", "defoliate", "defoliate_barrage", "air_strike"},
    "Air": {"airlift", "drop_pod", "mobile_spawn", "reinforce_squad", "withdraw_army"},
    "Armor": {"heavy_armor", "regen", "spore_reclaim", "cancel_and_heal", "salvage_unit"},
    "Range": {"artillery_barrage", "sniper", "suppress", "radar_array", "sniper_strike"},
    "Counters": {"anti_air", "siege", "counter_top", "hijack_top", "add_defense_and_cancel"},
    "Raids": {"stealth_strike", "spy", "assassinate", "sabotage", "flanker", "pillage"},
}


def catalog():
    return (load_index(ROOT / "data/cards.json", "cards"),
            load_index(ROOT / "data/factions.json", "factions"))


def is_eligible(card, factions):
    required = card.get("coalition_factions") or [card["faction"]]
    if card["faction"] != "neutral" and not set(required).issubset(factions):
        return False
    return card["tier"] < 3 or (len(factions) < 3 and card["faction"] == factions[0])


def matches_style(card, style):
    tags = set(card.get("abilities", [])) | {card.get("effect", {}).get("type")}
    return bool(tags & STYLES[style]) or (style == "Range" and card.get("range", 0) >= 3)


def deck_pool(cards, coalition, style):
    pool = {}
    for cid, card in cards.items():
        if is_eligible(card, coalition):
            pool.setdefault(card["card_type"], []).append(cid)
    weights = {}
    preferred = set()
    for cid in itertools.chain.from_iterable(pool.values()):
        card = cards[cid]
        if matches_style(card, style):
            preferred.add(cid)
        weights[cid] = (6 if cid in preferred else 1) * (0.35 if card["faction"] == "neutral" else 1)
    # Reuse these smaller candidate lists across all decks of this type.
    limits = {i: 1 if cards[i]["unique"] else 3 for i in weights}
    for kind in ("collector", "outpost", "firebase"):
        pool[kind] = [i for i in pool["facility"] if cards[i]["faction"] == coalition[0]
                      and cards[i].get("facility_kind") == kind]
    pool["cheap"] = [i for i in pool["unit"] if cards[i]["deck_points"] <= 5]
    for faction in coalition:
        pool["cheap", faction] = [i for i in pool["cheap"] if cards[i]["faction"] == faction]
    pool["preferred"] = [i for i in pool["unit"] if i in preferred]
    return pool, weights, preferred, limits


def build_deck(cards, coalition, style, number, rng, size=None, pools=None):
    primary = coalition[0]
    if pools is None:
        pools = {}
    if (coalition, style) not in pools:
        pools[coalition, style] = deck_pool(cards, coalition, style)
    pool, weights, preferred, limits = pools[coalition, style]
    bases = [i for i in pool["hq"] if cards[i]["faction"] == primary]
    # Rotate the HQ even when the number of styles is a multiple of the
    # number of HQ choices, so no style is tied to one particular HQ.
    base = bases[(number + number // len(STYLES)) % len(bases)]
    facilities, cheap, units, heroes, tech, events, tactics = 6, 7, 18, 2, 2, 5, 2
    bias = 0
    if size is not None:
        facilities = rng.randint(5, 7)
        cheap = size // 5
        units = round(size * rng.uniform(0.44, 0.58))
        support = size - units - facilities
        heroes = rng.randint(1, min(3, support - 4)) if size <= 39 else 1
        tech = rng.randint(1, min(4, support - heroes - 3))
        tactics = rng.randint(1, min(4, support - heroes - tech - 2))
        events = support - heroes - tech - tactics
        # Bigger decks need cheaper cards to stay under 200 points.
        bias = (190 / size - 5.4) * 1.2
    minimum = 175 if size is None else min(175, 5 * size + 10)

    def pick(category):
        options = pool[category]
        chances = [priority[i] / (1 + n) if (n := counts.get(i, 0)) < limits[i] else 0 for i in options]
        chosen = rng.choices(options, weights=chances)[0]
        counts[chosen] = counts.get(chosen, 0) + 1

    reserve = False
    for _ in range(150):
        priority = weights if not bias else {
            i: w * math.exp(bias * (cards[i]["deck_points"] - 5)) for i, w in weights.items()
        }
        counts = {}
        for kind in ("collector", "collector", "outpost", "outpost", "firebase"):
            pick(kind)
        for _ in range(facilities - 5):
            pick("facility")
        for faction in coalition:
            pick(("cheap", faction))
        for _ in range(cheap - len(coalition)):
            pick("cheap")
        extra = units - cheap
        if reserve and preferred.isdisjoint(counts):
            pick("preferred")
            extra -= 1
        for kind, copies in (("unit", extra), ("hero", heroes), ("tech", tech),
                             ("event", events), ("tactic", tactics)):
            for _ in range(copies):
                pick(kind)
        points = sum(cards[k]["deck_points"] * n for k, n in counts.items())
        if minimum <= points <= 200:
            if preferred.isdisjoint(counts):
                # A rare style miss gets a guaranteed unit on retry. Keep the
                # rest of the seeded field identical for paired comparisons.
                rng = copy.copy(rng)
                reserve = True
                continue
            return {"id": f"league_{number}", "name": f"{style} {number}", "style": style,
                    "primary_faction": primary, "factions": list(coalition), "hq_id": base,
                    "cards": [{"id": k, "count": v} for k, v in counts.items()]}
        if size is not None:
            bias += 0.35 if points < minimum else -0.35
    raise ValueError(f"Cannot build a legal {style} deck for {coalition}")


def make_roster(cycles, seed, varied=False):
    cards, factions = catalog()
    roster = (json.loads((ROOT / "data/starter_decks.json").read_bytes())["starter_decks"]
              + json.loads((ROOT / "tools/simulation_roster.json").read_bytes())["decks"])
    rng = random.Random(seed)
    pools = {}
    for _ in range(cycles):
        for primary in factions:
            others = [f for f in factions if f != primary]
            for count in range(3):
                for allies in itertools.combinations(others, count):
                    for style in STYLES:
                        n = len(roster)
                        size = 30 + (n + n // len(STYLES)) % 16 if varied else None
                        roster.append(build_deck(cards, (primary, *allies), style, n, rng, size, pools))
    return roster


def sweep_decks(seed, full, games=None, start=0):
    cards, factions = catalog()
    rng = random.Random(seed)
    pools = {}
    if games is None:
        games = deck_sweep.plan(cards, factions, STYLES, MAPS, seed, full)
    for n, (style, coalition, hq, size) in enumerate(itertools.chain.from_iterable(games), start):
        deck = build_deck(cards, coalition, style, n, rng, size, pools)
        deck["hq_id"] = hq
        yield deck


class SweepRoster:
    """Keep 100k decks as compact JSON lines. Expand only the current batch."""

    def __init__(self, data):
        self.lines = data

    def __len__(self):
        return len(self.lines)

    def __getitem__(self, index):
        return json.loads(self.lines[index])

    @classmethod
    def generate(cls, seed, full, games=None, start=0):
        return cls([json.dumps(d, separators=(",", ":")).encode() for d in sweep_decks(seed, full, games, start)])

    @classmethod
    def load(cls, archive):
        # The compressed file is an ordinary JSON array, one Wardeck per line.
        with gzip.GzipFile(fileobj=io.BytesIO(archive)) as source:
            return cls([line.strip(b"[],\n") for line in source])

    def save(self):
        data = io.BytesIO()
        with gzip.GzipFile(mode="wb", fileobj=data, compresslevel=1, mtime=0) as target:
            target.write(b"[")
            for i, line in enumerate(self.lines):
                target.write((b",\n" if i else b"") + line)
            target.write(b"]")
        return data.getvalue()


def check_roster(decks):
    cards, factions = catalog()
    if not isinstance(decks, (list, SweepRoster)) or len(decks) < 2 or len(decks) % 2:
        raise ValueError("Use an even number of decks, at least two.")
    seen = set()
    used = set()
    for deck in decks:
        if not isinstance(deck, dict) or not isinstance(deck.get("name"), str):
            raise ValueError("A roster must contain named Wardecks.")
        if not isinstance(deck.get("hq_foil", False), bool):
            raise ValueError("hq_foil must be a boolean.")
        counts, _ = validate_deck(deck, cards, factions)
        if deck.get("budget", 200) != 200:
            raise ValueError("The league uses a 200-point budget.")
        key = deck["hq_id"], tuple(sorted(deck["factions"])), tuple(sorted(counts.items()))
        signature = hashlib.sha256(repr(key).encode()).digest()
        if signature in seen:
            raise ValueError(f"Duplicate deck {deck['name']}")
        seen.add(signature)
        used.update(counts)
        used.add(deck["hq_id"])
    return len(used)


class Schedule:
    """Circle method with random access so a million-game run needs no job list."""

    def __init__(self, count, rounds, seed, maps, players, mirrored, different_styles=False):
        if count % 2 or not 0 < rounds < count:
            raise ValueError("Use an even deck count and 1 to deck count minus 1 rounds.")
        if maps == "sweep" and rounds != 1:
            raise ValueError("Each deck gets one opponent in a sweep.")
        self.order = list(range(count))
        if maps != "sweep":
            random.Random(seed).shuffle(self.order)
        self.seed = seed
        self.maps = maps
        self.players = players
        self.different_pilots = players == "mixed" or different_styles
        self.legs = (4 if self.different_pilots else 2) if mirrored else 1
        self.per_pair = self.legs * (len(MAPS) if maps == "all" else 1)
        self.stride = len(MAPS) if maps == "rotate" else 1
        self.roles = self._mixed_roles() if self.different_pilots and not mirrored and maps != "sweep" else None
        self.rounds = rounds
        self.pairs = count // 2 * rounds
        # Godot parses JSON numbers as doubles.
        if seed < 0 or seed + len(self) > 2**53:
            raise ValueError("Choose a nonnegative seed that fits every match in 53 bits.")

    def __len__(self):
        return self.pairs * self.per_pair

    def _positions(self, turn, slot):
        # Only the first deck stays put. All others advance once per round.
        ring = len(self.order) - 1
        return (1 + (slot - 1 - turn) % ring if slot else 0, 1 + (-1 - slot - turn) % ring)

    def _mixed_roles(self):
        # Two rounds on the same map form disjoint even cycles. Alternate AI
        # assignments along each cycle and invert them in the second round.
        # Subsequent pairs of rounds use the same pattern rotated on the ring.
        neighbors = [[] for _ in self.order]
        for turn in (0, self.stride):
            for slot in range(len(self.order) // 2):
                a, b = self._positions(turn, slot)
                neighbors[a].append(b)
                neighbors[b].append(a)
        roles = [None] * len(self.order)
        for root in range(len(roles)):
            if roles[root] is not None:
                continue
            roles[root] = 0
            pending = [root]
            while pending:
                deck = pending.pop()
                for other in neighbors[deck]:
                    if roles[other] is None:
                        roles[other] = 1 - roles[deck]
                        pending.append(other)
        return roles

    def __getitem__(self, index):
        if not 0 <= index < len(self):
            raise IndexError(index)
        pair, sub = divmod(index, self.per_pair)
        preset, leg = divmod(sub, self.legs)
        count = len(self.order)
        turn, slot = divmod(pair, count // 2)
        seat = -1 if self.players == "heuristic" else leg // 2
        if self.maps == "sweep":
            # Consecutive entries were designed as a pair. Seats are already
            # randomized. Alternate the neural seat independently on each map.
            if self.different_pilots and self.legs == 1:
                seat = (pair // len(MAPS)) % 2
            a = pair * 2 + leg % 2
            return [index, MAPS[pair % len(MAPS)], self.seed + index - leg, a, a ^ 1, seat]
        a, b = (self.order[i] for i in self._positions(turn, slot))
        orientation = slot if slot else turn
        if self.roles is not None:
            visit, board_index = divmod(turn, self.stride)
            block, second = divmod(visit, 2)
            first, _ = self._positions(second * self.stride, slot)
            # Vary the seating independently of the AI assignment.
            orientation ^= slot // 2
            seat = (self.roles[first] + second + block + board_index + orientation) % 2
        if (orientation + leg) % 2:
            a, b = b, a
        board = self.maps
        if board in ("all", "rotate"):
            board = MAPS[preset if board == "all" else turn % len(MAPS)]
        return [index, board, self.seed + index - leg, a, b, seat]

    def dispatch(self):
        if self.maps != "rotate":
            yield from self
            return
        # Interleave maps so an early stop still samples long games. Spread
        # the starting slots around the circle to cover new decks first.
        slots = len(self.order) // 2
        for start in range(0, self.rounds, len(MAPS)):
            count = min(len(MAPS), self.rounds - start)
            for i in range(slots):
                for offset in range(count):
                    slot = (i + slots * offset // count) % slots
                    pair = (start + offset) * slots + slot
                    for leg in range(self.legs):
                        yield self[pair * self.legs + leg]


def fingerprint():
    digest = hashlib.sha256()
    paths = [Path(__file__).resolve(), ROOT / "tools/deck_sweep.py", ROOT / "tools/lint_cards.py",
             ROOT / "tests/deck_league.gd", ROOT / "tests/test_student_parity.gd",
             ROOT / "tools/ml_worker.gd", ROOT / "project.godot", *sorted((ROOT / "src").rglob("*.gd")),
             *sorted((ROOT / "data").glob("*.json")), ROOT / "data/neural_student.jmnet"]
    for path in paths:
        digest.update(path.read_bytes())
    return digest.hexdigest()


def card_counts(deck, row, seat):
    listed = Counter()
    for card in deck["cards"]:
        listed[card["id"]] += card["count"]
    opening = Counter(row["opening"][seat])
    left = Counter(row["undrawn"][seat])
    excess = opening + left - listed
    if sum(opening.values()) != 6 or excess:
        raise ValueError(f"Inconsistent opening or remaining deck for match {row['id']}, "
                         f"seat {seat}, excess cards {dict(excess)}")
    return listed, opening, left


def validate_result(row, job, record_cards=False, decks=None):
    idx = job[0]
    numbers = ("id", "seed", "left", "right", "seat", "winner", "r", "steps")
    if not isinstance(row, dict) or any(type(row.get(k)) is not int for k in numbers):
        raise ValueError(f"Invalid integer in match {idx}")
    if [row.get(k) for k in ("id", "map", "seed", "left", "right", "seat")] != job:
        raise ValueError(f"Match {idx} does not match its schedule")
    if (row["winner"] not in (0, 1) or row.get("win_type") not in ("vp", "hq", "round_limit")
            or not 1 <= row["r"] <= row["steps"]):
        raise ValueError(f"Invalid match outcome for {idx}")
    for key in ("battles", "advances", "clears", "sieges", "vp"):
        totals = row.get(key)
        if not isinstance(totals, list) or len(totals) != 2 or any(type(n) is not int or n < 0 for n in totals):
            raise ValueError(f"Invalid {key} in match {idx}")
    for p, battles in enumerate(row["battles"]):
        if not row["advances"][p] <= row["clears"][p] <= battles or row["sieges"][p] > battles:
            raise ValueError(f"Inconsistent combat statistics in match {idx}")
    if record_cards:
        for key in ("opening", "played", "undrawn"):
            hands = row.get(key)
            if (not isinstance(hands, list) or len(hands) != 2
                    or any(not isinstance(hand, list) or (key == "opening" and len(hand) != 6)
                           or any(not isinstance(c, str) or not c for c in hand) for hand in hands)):
                raise ValueError(f"Invalid {key} in match {idx}")
        if decks is not None:
            for p, seat in enumerate(("left", "right")):
                card_counts(decks[row[seat]], row, p)


def read_results(path, jobs, record_cards=False, decks=None):
    done = bytearray(len(jobs))
    if path.exists():
        with path.open("rb+") as src:
            while line := src.readline():
                try:
                    row = json.loads(line)
                except (json.JSONDecodeError, UnicodeDecodeError):
                    if line.endswith(b"\n"):
                        raise
                    # A crash during a write can leave an incomplete final
                    # record. All complete lines must still pass validation.
                    src.truncate(src.tell() - len(line))
                    print("Retrying an interrupted final record.")
                    break
                idx = row.get("id") if isinstance(row, dict) else None
                if type(idx) is not int or not 0 <= idx < len(jobs) or done[idx]:
                    raise ValueError(f"Unexpected or repeated match ID {idx}")
                validate_result(row, jobs[idx], record_cards, decks)
                done[idx] = 1
                if not line.endswith(b"\n"):
                    src.write(b"\n")
    return done


def pack_batch(decks, jobs):
    # Parse just the participating decks in each process, even for huge fields.
    local = {}
    batch = []
    for idx, board, seed, a, b, seat in jobs:
        left = local.setdefault(a, len(local))
        right = local.setdefault(b, len(local))
        batch.append([idx, board, seed, left, right, seat])
    return {"decks": [decks[i] for i in local], "jobs": batch}, list(local)


def worker_lines(stream, stop, stall_seconds):
    # A blocked pipe read must not keep a failed or interrupted run locked.
    lines = queue.SimpleQueue()

    def pump():
        try:
            for line in stream:
                lines.put(line)
        finally:
            lines.put(None)

    threading.Thread(target=pump, daemon=True).start()
    last = time.monotonic()
    while not stop.is_set():
        try:
            line = lines.get(timeout=0.5)
        except queue.Empty:
            if stall_seconds and time.monotonic() - last > stall_seconds:
                raise TimeoutError(f"No Godot output for {stall_seconds} seconds")
            continue
        if line is None:
            return
        last = time.monotonic()
        yield line


def run_batch(godot, decks, jobs, players, deadline, write, stop, stall_seconds=600, record_cards=False,
              personality=None, opponent_personality=None):
    with tempfile.TemporaryDirectory(prefix="jm-league-") as work:
        folder = Path(work)
        batch_file = folder / "jobs.json"
        payload, original = pack_batch(decks, jobs)
        batch_file.write_text(json.dumps(payload, separators=(",", ":")))
        cmd = [godot, "--headless", "--path", str(ROOT), "--log-file", str(folder / "godot.log"),
               "--script", "res://tests/deck_league.gd", "--", f"--jobs={batch_file}",
               f"--players={players}"]
        if personality:
            cmd.append(f"--personality={personality}")
        if opponent_personality:
            cmd.append(f"--opponent-personality={opponent_personality}")
        if deadline:
            # Python and Godot use different clock origins. Pass a duration
            # so neither process depends on adjustments to the system clock.
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return
            cmd.append(f"--budget-seconds={remaining}")
        if record_cards:
            cmd.append("--record-cards")
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace")
        seen = 0
        complete = False
        messages = deque(maxlen=8)
        try:
            for line in worker_lines(proc.stdout, stop, stall_seconds):
                if line.startswith("GAME "):
                    row = json.loads(line[5:])
                    if seen >= len(jobs):
                        raise RuntimeError("Worker returned more games than requested")
                    validate_result(row, payload["jobs"][seen], record_cards, payload["decks"])
                    row["left"], row["right"] = original[row["left"]], original[row["right"]]
                    write(row)
                    seen += 1
                elif line.startswith("[PASS]"):
                    complete = True
                elif "SCRIPT ERROR" in line or "[FAIL]" in line or "ERROR:" in line:
                    raise RuntimeError(line.strip())
                elif line.strip():
                    messages.append(line.rstrip())
            if stop.is_set():
                return
            if proc.wait(timeout=5) or not complete or (seen != len(jobs) and (not deadline or time.monotonic() < deadline)):
                raise RuntimeError(f"Worker stopped after {seen} of {len(jobs)} games\n" + "\n".join(messages))
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=3)
            proc.stdout.close()


def play(args, jobs, done, decks, result_file, deadline=0):
    started = time.monotonic()
    stop = threading.Event()
    lock = threading.Lock()
    count = 0
    remaining = (job for job in jobs.dispatch() if not done[job[0]])
    with result_file.open("a", encoding="utf-8") as output:
        def write(row):
            nonlocal count
            with lock:
                output.write(json.dumps(row, separators=(",", ":")) + "\n")
                output.flush()
                count += 1
                if count % 100 == 0:
                    print(f"{count} new games at {count / (time.monotonic() - started):.3f} games/s", flush=True)

        with ThreadPoolExecutor(max_workers=args.workers) as pool:
            running = set()
            try:
                while True:
                    while len(running) < args.workers and (not deadline or time.monotonic() < deadline):
                        batch = list(itertools.islice(remaining, args.batch))
                        if not batch:
                            break
                        running.add(pool.submit(run_batch, args.godot, decks, batch, args.players,
                                                deadline, write, stop, args.stall_seconds, args.record_cards,
                                                args.personality, args.opponent_personality))
                    if not running:
                        break
                    finished, running = wait(running, return_when=FIRST_COMPLETED)
                    for job in finished:
                        job.result()
            finally:
                stop.set()
    elapsed = time.monotonic() - started
    if count:
        print(f"{count} new games in {elapsed:.1f}s of play, {count/elapsed:.3f} games/s excluding setup.")
    return count


def controller(players, row, seat):
    if row["seat"] == seat:
        return row.get("personality", "neural")
    return row.get("opponent_personality", "neural") if players == "neural" else "heuristic"


def record_usage(totals, decks, players, row):
    """Count player-games for each card, regardless of the number of copies."""
    for p, seat in enumerate(("left", "right")):
        pilot = controller(players, row, p)
        by_card = totals.setdefault(pilot, {})
        listed, opening, left = card_counts(decks[row[seat]], row, p)
        used = Counter(row["played"][p])
        for cid in listed.keys() | used.keys():
            counts = by_card.setdefault(cid, Counter())
            counts["listed"] += int(cid in listed)
            counts["opening"] += int(cid in opening)
            counts["drawn"] += int(listed[cid] > left[cid])
            counts["played"] += int(cid in used)
            counts["plays"] += used[cid]


def report(decks, jobs, path, record_cards=False):
    wins = Counter()
    played = Counter()
    endings = Counter()
    boards = Counter()
    usage = {}
    matchups = {}
    labels = {}
    pairs = bytearray(jobs.pairs)
    with path.open() as src:
        for line in src:
            row = json.loads(line)
            pairs[row["id"] // jobs.per_pair] = 1
            seats = [row["left"], row["right"]]
            played.update(seats)
            wins[seats[row["winner"]]] += 1
            endings[row["win_type"]] += 1
            boards[row["map"]] += 1
            # A one-game deck has no useful individual rating. Group both
            # sides by map, pilot and opposing styles, keeping raw counts so
            # blocks and partial runs can be combined without averaging rates.
            for i in seats:
                if i not in labels:
                    style = decks[i].get("style")
                    labels[i] = style if isinstance(style, str) and style in STYLES else "Other"
            board = matchups.setdefault(row["map"], {})
            for p, i in enumerate(seats):
                pilot = controller(jobs.players, row, p)
                own = board.setdefault(pilot, {}).setdefault(labels[i], {})
                counts = own.setdefault(labels[seats[1 - p]], Counter())
                counts.update(games=1, wins=int(p == row["winner"]), left=int(p == 0),
                              battles=row["battles"][p], clears=row["clears"][p], advances=row["advances"][p])
            if record_cards:
                record_usage(usage, decks, jobs.players, row)
    summary = {"games": sum(endings.values()), "pairings": sum(pairs), "decks_played": len(played),
               "endings": endings, "maps": boards, "matchups": matchups}
    if record_cards:
        summary["card_usage"] = usage
    if jobs.maps == "sweep":
        # Every deck faces just one opponent in a sweep. Avoid ranking
        # thousands of one-game records or writing them out a second time.
        styles = {}
        for i in played:
            row = styles.setdefault(labels[i], {"games": 0, "wins": 0})
            row["games"] += played[i]
            row["wins"] += wins[i]
        summary["styles"] = styles
    else:
        summary["decks"] = [{"index": i, "name": d["name"], "games": played[i], "wins": wins[i]}
                            for i, d in enumerate(decks)]
    return summary


@contextmanager
def locked_schedule(path):
    # Use the schedule itself as an advisory lock. The OS releases it on exit,
    # even when the controller crashes in the middle of a tournament.
    with path.open("a+b") as manifest:
        manifest.seek(0)
        try:
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(manifest.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(manifest, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise ValueError(f"Cannot lock {path}. Check for another running tournament.") from exc
        yield manifest


def file_digest(path):
    digest = hashlib.sha256()
    with path.open("rb") as src:
        for chunk in iter(lambda: src.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_summary(path, value):
    staging = path.with_suffix(".json.tmp")
    staging.write_text(json.dumps(value, indent=2))
    staging.replace(path)


def block_digest(folder):
    files = ("schedule.json", "decks.json.gz", "matches.jsonl", "summary.json")
    return " ".join(file_digest(folder / name) for name in files)


def saved_counts(folder, settings):
    """Only reuse a summary for this exact block and its unchanged match log."""
    try:
        marker = (folder / "summary.sha256").read_text().strip()
        if marker != block_digest(folder):
            return None
        saved = json.loads((folder / "schedule.json").read_bytes())
        if any(saved.get(k) != v for k, v in settings.items()):
            return None
        return json.loads((folder / "summary.json").read_bytes())
    except (FileNotFoundError, ValueError):
        return None


def add_counts(total, summary):
    """The sweep summary contains only additive counts, including card usage."""
    for key, value in summary.items():
        if isinstance(value, dict):
            add_counts(total.setdefault(key, {}), value)
        else:
            total[key] = total.get(key, 0) + value


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("output", type=Path, help="Dedicated run folder outside the exported game, e.g. ml/runs/screen")
    parser.add_argument("--workers", type=int, default=min(4, os.cpu_count() or 1))
    parser.add_argument("--batch", type=int, default=24, help="Matches per Godot process")
    parser.add_argument("--minutes", type=float, default=0,
                        help="Include setup in the time budget. Finish active games. Zero runs to completion.")
    parser.add_argument("--stall-seconds", type=int, default=600, help="Fail a silent worker after this long. Zero disables.")
    parser.add_argument("--seed", type=int, default=4132100)
    parser.add_argument("--rounds", type=int, help="Different opponents per Wardeck (default 12)")
    parser.add_argument("--maps", choices=("rotate", "all", *MAPS), help="Map selection (default rotate)")
    parser.add_argument("--players", choices=("heuristic", "neural", "mixed"), default="heuristic")
    parser.add_argument("--personality", choices=PERSONALITIES, help="Neural play style (default strategist)")
    parser.add_argument("--opponent-personality", choices=PERSONALITIES,
                        help="With two neural players, use this style for the other seat (default same)")
    parser.add_argument("--mirrored", action="store_true",
                        help="Swap seats. Different AIs or styles also swap which one controls each deck.")
    parser.add_argument("--record-cards", action="store_true", help="Record opening hands, cards played and cards left in the deck")
    parser.add_argument("--godot", default=shutil.which("godot"))
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--cycles", type=int, default=1, help="330 generated decks per cycle. Zero uses only the stock 14.")
    source.add_argument("--roster", type=Path, help="Custom JSON list of Wardecks instead of the generated list")
    source.add_argument("--sweep", choices=("maps", "full"),
                        help="Two new decks per game. Cover sizes, HQs and coalitions on every map, "
                             "or extend to all 54,615 coalition and style matchups.")
    parser.add_argument("--pairs", type=int, help="Number of sweep pairings. With --sweep full, extend to 1,471,635.")
    parser.add_argument("--varied", action="store_true", help="Vary deck size (30–45) and card mix across styles")
    args = parser.parse_args()
    if args.personality and args.players == "heuristic":
        parser.error("--personality requires --players mixed or neural.")
    if args.opponent_personality and args.players != "neural":
        parser.error("--opponent-personality requires --players neural.")
    if args.sweep and (args.maps or args.rounds is not None or args.varied):
        parser.error("A sweep sets its own rounds, maps and deck sizes.")
    if args.pairs is not None and not args.sweep:
        parser.error("--pairs requires --sweep.")
    if args.seed < 0 or args.seed + 4 * (args.pairs or 0) > 2**53:
        parser.error("Choose a nonnegative seed that fits every match in 53 bits.")
    args.maps = "sweep" if args.sweep else args.maps or "rotate"
    if args.rounds is None:
        args.rounds = 1 if args.sweep else 12
    if (not args.godot or min(args.workers, args.batch, args.rounds) < 1
            or not math.isfinite(args.minutes * 60) or min(args.cycles, args.minutes, args.stall_seconds) < 0):
        parser.error("Godot is required. Use positive counts and nonnegative minutes and cycles.")
    if args.roster and args.varied:
        parser.error("--varied only applies to generated decks.")
    started = time.monotonic()
    played = run_tournament(args, parser, started)
    elapsed = time.monotonic() - started
    unit = "game" if played == 1 else "games"
    print(f"This run completed {played:,} new {unit} in {elapsed:.1f}s including setup and reporting.")
    if played and elapsed > 0:
        print(f"Overall rate {played / elapsed:.3f} games/s.")


def run_tournament(args, parser, started):
    """Count new completions across blocks, excluding results loaded on resume."""
    # Counterplay also calls this entry point with the default pilots.
    args.personality = getattr(args, "personality", None) or ("strategist" if args.players != "heuristic" else None)
    args.opponent_personality = getattr(args, "opponent_personality", None) or (
        args.personality if args.players == "neural" else None)
    deadline = started + args.minutes * 60 if args.minutes else 0
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    version = subprocess.check_output([args.godot, "--version"], text=True).strip()
    settings = {"game": fingerprint(), "godot": version, "seed": args.seed, "maps": args.maps, "record_cards": args.record_cards,
                "players": args.players, "mirrored": args.mirrored, "rounds": args.rounds, "sweep": args.sweep,
                "personality": args.personality, "opponent_personality": args.opponent_personality}
    if args.pairs is None:
        _, _, played = run_schedule(args, parser, out, settings, deadline=deadline)
        return played
    cards, factions = catalog()
    full = args.sweep == "full"
    base = deck_sweep.plan(cards, factions, STYLES, MAPS, args.seed, full)
    try:
        blocks = deck_sweep.blocks(base, full, args.pairs)
    except ValueError as exc:
        parser.error(str(exc))
    if len(blocks) == 1:
        _, _, played = run_schedule(args, parser, out, {**settings, "pairs": args.pairs},
                                    lambda: base[:args.pairs], deadline)
        return played
    series = out / "series.json"
    if not series.exists() and any(out.iterdir()):
        parser.error("Choose an empty folder or a matching saved series.")
    with locked_schedule(series) as handle:
        settings.update(pairs=args.pairs)
        saved = json.loads(handle.read() or b"{}")
        if saved and settings != saved:
            parser.error("The game or series changed. Use a new output folder.")
        if not saved:
            handle.write(json.dumps(settings, indent=2).encode())
            handle.flush()
        total = {}
        played = 0
        for block, offset, length in blocks:
            folder = out / f"block-{block:02}"
            # Reserve four seeds per pairing even if the run is unmirrored.
            part = {**settings, "block": block, "offset": offset, "seed": args.seed + 4 * offset}
            if deadline and time.monotonic() >= deadline:
                # A short budget may end while checking existing work.
                if folder.exists():
                    cached = saved_counts(folder, part)
                    if cached is None:
                        print(f"Excluded unverified counts for {folder.name}. Resume to check the match log.")
                    else:
                        add_counts(total, cached)
                continue

            def fixtures(index=block, size=length):
                return deck_sweep.rotate(base, cards, index)[:size]

            print(f"Block {block + 1}/{len(blocks)}, {offset:,} previous pairings", flush=True)
            summary, complete, new_games = run_schedule(args, parser, folder, part, fixtures, deadline)
            played += new_games
            add_counts(total, summary)
            if not complete and not deadline:
                break
        if not total:
            total = {"games": 0, "pairings": 0, "decks_played": 0, "endings": {}, "maps": {}, "matchups": {}}
        write_summary(out / "summary.json", total)
        print(f"Series has {total['games']:,} games across {total['pairings']:,}/{args.pairs:,} pairs.")
        return played


def run_schedule(args, parser, out, settings, fixtures=None, deadline=0):
    out.mkdir(parents=True, exist_ok=True)
    seed = settings["seed"]
    roster_file = out / ("decks.json.gz" if args.sweep else "decks.json")
    manifest = out / "schedule.json"
    results = out / "matches.jsonl"
    report_file = out / "summary.json"
    if not manifest.exists() and any(out.iterdir()):
        parser.error("Choose an empty folder or a matching saved run.")
    with locked_schedule(manifest) as handle:
        saved = json.loads(handle.read() or b"{}")
        if saved and any(saved.get(k) != v for k, v in settings.items()):
            parser.error("The game or schedule changed. Use a new output folder.")
        if args.sweep:
            if saved:
                # Skip decoding 100,000 decks on each restart of a long run.
                # Any changed file, including the compressed roster, invalidates the summary.
                if "block" in settings:
                    cached = saved_counts(out, settings)
                    if cached is not None and cached["games"] == saved["games"]:
                        return cached, True, 0
                roster = roster_file.read_bytes()
                if hashlib.sha256(roster).hexdigest() != saved["roster"]:
                    parser.error("The saved roster changed. Use a new output folder.")
                decks = SweepRoster.load(roster)
            else:
                print("Generating the sweep roster...", flush=True)
                games = fixtures() if fixtures else None
                decks = SweepRoster.generate(seed, args.sweep == "full", games, 2 * settings.get("offset", 0))
                roster = decks.save()
        else:
            decks = json.loads(args.roster.read_bytes()) if args.roster else make_roster(args.cycles, seed, args.varied)
            roster = json.dumps(decks, separators=(",", ":")).encode()
        coverage = saved["cards"] if saved and args.sweep else check_roster(decks)
        different_styles = args.players == "neural" and args.personality != args.opponent_personality
        jobs = Schedule(len(decks), args.rounds, seed, args.maps, args.players, args.mirrored, different_styles)
        settings.update(games=len(jobs), cards=coverage, roster=hashlib.sha256(roster).hexdigest())
        if saved:
            if saved != settings or (not args.sweep and roster_file.read_bytes() != roster):
                parser.error("The roster or schedule changed. Use a new output folder.")
        else:
            # If interrupted before the manifest was flushed, only an
            # identical roster (or the prefix already written) is safe to retry.
            if (any(entry not in (manifest, roster_file) for entry in out.iterdir())
                    or (roster_file.exists() and not roster.startswith(roster_file.read_bytes()))):
                parser.error("No valid schedule for existing data. Use a new output folder.")
            roster_file.write_bytes(roster)
            handle.write(json.dumps(settings, indent=2).encode())
            handle.flush()
        done = read_results(results, jobs, args.record_cards, decks)
        print(f"{len(decks):,} decks, {coverage} cards, {jobs.pairs:,} distinct pairings, "
              f"{sum(done):,}/{len(jobs):,} games already saved.", flush=True)
        played = play(args, jobs, done, decks, results, deadline)
        summary = report(decks, jobs, results, args.record_cards)
        write_summary(report_file, summary)
        if "block" in settings:
            (out / "summary.sha256").write_text(block_digest(out) + "\n")
        print(f"Saved {summary['games']:,}/{len(jobs):,} matches across {summary['pairings']:,} pairs "
              f"and {summary['decks_played']:,} decks in {out}")
        return summary, summary["games"] == len(jobs), played


if __name__ == "__main__":
    main()
