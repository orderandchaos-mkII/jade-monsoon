"""Pair fresh Wardecks to cover the most different matchups per game."""

import itertools
import random
from collections import defaultdict


def pairs(values, same):
    if same:
        return list(itertools.combinations_with_replacement(values, 2))
    return list(itertools.product(values, repeat=2))


def plan(cards, factions, styles, boards, seed, full=False):
    """Return pairs of (preference, coalition, HQ, deck size), interleaving maps."""
    rng = random.Random(seed)
    hqs = [cid for cid, c in cards.items() if c["card_type"] == "hq"]
    coalitions = {}
    for primary in factions:
        allies = [f for f in factions if f != primary]
        coalitions[primary] = [(primary, *a) for n in range(3) for a in itertools.combinations(allies, n)]

    # Each map needs a game for every pair of (preference, size). Fit all
    # pairs of (preference, HQ) into those games too (15 HQs vs 16 sizes).
    buckets = defaultdict(list)
    sizes = {}
    for a, b in pairs(sorted(styles), True):
        sizes[a, b] = pairs(range(30, 46), a == b)
        heads = pairs(hqs, a == b)
        for x, y in heads + rng.sample(heads, len(sizes[a, b]) - len(heads)):
            (p, s, h), (q, t, k) = sorted(((cards[x]["faction"], a, x), (cards[y]["faction"], b, y)))
            buckets[p, q].append((s, t, h, k))

    # Cycle through every coalition pair for each pair of primary factions.
    # A given pair of preferences occupies at most 18 consecutive slots.
    # Rotating by at least 22 on the next map avoids repeating a matchup.
    rotations = {}
    for p, q in buckets:
        options = (pairs(coalitions[p], True) if p == q
                   else list(itertools.product(coalitions[p], coalitions[q])))
        if len(options) > len(buckets[p, q]):
            raise ValueError("Insufficient slots to cover all coalitions.")
        rng.shuffle(options)
        rotations[p, q] = options

    used = set()
    rows = [[] for _ in boards]
    for board, games in enumerate(rows):
        remaining = {k: rng.sample(v, len(v)) for k, v in sizes.items()}
        for (p, q), slots in buckets.items():
            options = rotations[p, q]
            shift = board * len(options) // len(rows)
            for i, (a, b, x, y) in enumerate(sorted(slots)):
                c, d = options[(i + shift) % len(options)]
                if p == q and rng.randrange(2):
                    c, d = d, c
                used.add(tuple(sorted(((a, c), (b, d)))))
                u, v = remaining[min(a, b), max(a, b)].pop()
                if a > b or (a == b and rng.randrange(2)):
                    u, v = v, u
                games.append(((a, c, x, u), (b, d, y, v)))
        rng.shuffle(games)
    if len(used) != sum(map(len, rows)):
        raise ValueError("Insufficient coalition combinations to keep matchups distinct.")

    result = list(itertools.chain.from_iterable(zip(*rows)))
    if full:
        # Complete the larger matrix once across all maps, including mirrors.
        builds = [(s, c) for s in styles for group in coalitions.values() for c in group]
        pending = [p for p in pairs(sorted(builds), True) if p not in used]
        rng.shuffle(pending)
        choices = {f: [h for h in hqs if cards[h]["faction"] == f] for f in factions}
        for game in pending:
            result.append(tuple((s, c, rng.choice(choices[c[0]]), rng.randint(30, 45)) for s, c in game))
    # Keep the same shuffled seats for the first 13,968 games in both modes.
    seats = random.Random(seed)
    return [game if seats.randrange(2) else game[::-1] for game in result]


def blocks(games, full, limit):
    """Split a long sweep at roster boundaries, without storing millions of jobs."""
    if limit is None:
        limit = len(games)
    if limit < 1:
        raise ValueError("Request at least one pairing.")
    # Two different builds have 3 × 3 HQ choices. Against the same build,
    # reversing the HQs is the same matchup, so only six choices are needed.
    mirrors = sum(a[:2] == b[:2] for a, b in games)
    layout = []
    offset = 0
    for block in range(27 if full else 1):
        size = len(games) - (mirrors if block % 9 >= 6 else 0)
        length = min(size, limit - offset)
        layout.append((block, offset, length))
        offset += length
        if offset == limit:
            return layout
    raise ValueError(f"This sweep covers at most {offset:,} pairings.")


def rotate(games, cards, block):
    """Visit every HQ pairing once per nine blocks, then change maps."""
    if not block:
        return games
    hqs = defaultdict(list)
    for cid, card in cards.items():
        if card["card_type"] == "hq":
            hqs[card["faction"]].append(cid)
    if any(len(v) != 3 for v in hqs.values()):
        raise ValueError("Extended sweeps require three HQs per faction.")
    choices = {p: pairs(v, True) for p, v in hqs.items()}
    lap, phase = divmod(block, 9)
    row, col = divmod(phase, 3)
    result = []
    for (s, c, h, u), (t, d, k, v) in games:
        left, right = hqs[c[0]], hqs[d[0]]
        if (s, c) == (t, d):
            if phase >= 6:
                continue
            options = choices[c[0]]
            start = (h, k) if left.index(h) <= left.index(k) else (k, h)
            h, k = options[(options.index(start) + phase) % 6]
        else:
            # The two offsets cover the full 3 × 3 grid, with each HQ
            # represented on each side in every group of three blocks.
            h = left[(left.index(h) + col + row) % 3]
            k = right[(right.index(k) + col - row) % 3]
        u = 30 + (u - 30 + 5 * block) % 16
        v = 30 + (v - 30 + 5 * block) % 16
        game = (s, c, h, u), (t, d, k, v)
        result.append(game[::-1] if lap == 1 else game)
    # Rotate within each three-game group, keeping its controller assignment.
    # Each pairing sees every map and changes sides on the middle lap.
    if len(result) % 3:
        raise ValueError("The sweep cannot assign maps evenly.")
    shift = (col + lap) % 3
    if shift:
        for start in range(0, len(result), 3):
            triplet = result[start:start + 3]
            result[start:start + 3] = triplet[-shift:] + triplet[:-shift]
    return result
