#!/usr/bin/env python3
"""Build a standalone Pages site from docs, shared fonts and a fresh Godot export."""

import base64
import hashlib
from collections import Counter
from html import escape
import json
import mmap
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import urlsplit

if __package__:
    from .lint_cards import opening_chance, validate_deck
else:
    from lint_cards import opening_chance, validate_deck


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build" / "site"
FONT_URL = re.compile(r"""url\(['"](?:\.\./)?fonts/([\w.-]+)['"]\)""")
LOCAL_URL = re.compile(r"""(?:\b(?:src|href|poster|property=['"]og:image['"]\s+content)=|url\()['"]?([^'")\s]+)""")


# These five cards have lightweight WebP layers for the landing page.
SIGNATURE_CARDS = {
    "sol_dreadnought": "#f2b84b", "riv_spooky": "#c8ff2e", "myc_goliath": "#00e5c3",
    "kur_hero_rei": "#ff3b6b", "rus_colossus": "#ff7a2e",
}

RARITIES = ("common", "uncommon", "rare", "epic")

# Each recipe starts with a free deck. The single swap keeps both outposts.
STARTER_SWAPS = (
    ("starter_solari_noir_dual", "Munitions", ("sol_tactic_salvo",), ("sol_event_supply",)),
    ("starter_solari_noir_dual", "Light Supply", ("sol_outpost", "sol_tactic_salvo"), ("sol_event_supply", "sol_event_supply")),
    ("starter_riverine_mono", "Light Supply", ("riv_outpost", "riv_tactic_broken_arrow"), ("riv_event_airdrop", "merc_event_convoy")),
)


def rarity_mark(rarity):
    """The same stripe count and word as the in-game card face."""
    stripes = '<i aria-hidden="true"></i>' * (RARITIES.index(rarity) + 1)
    return f'<span class="holo-grade" data-rarity="{rarity}">{stripes}<b>{rarity}</b></span>'


def deck_controls(deck, hint):
    """Mirror WardeckValidator.encode_deck_code. Leave out league metadata."""
    share = dict(n=deck["name"], p=deck["primary_faction"], f=deck["factions"], h=deck["hq_id"],
                 b=deck.get("budget", 200), c=deck["cards"])
    code = base64.b64encode(json.dumps(share, separators=(",", ":")).encode()).decode()
    return (
        f'<button type="button" class="copy-deck" aria-label="Copy deck code for {escape(deck["name"])}">Copy deck code</button>'
        f'<small role="status">{escape(hint)}</small>'
        f'<input hidden type="text" readonly aria-label="Deck code for {escape(deck["name"])}" value="JM1:{code}">'
    )


def supply_odds(counts, cards):
    drops = sum(n for cid, n in counts.items() if cards[cid].get("subtype") == "supply_drop")
    return drops, opening_chance(counts, cards, drops)


def render_starter_swaps(cards, factions):
    """Check every published starter edit and compute its opening odds."""
    decks = json.loads((ROOT / "data/starter_decks.json").read_bytes())["starter_decks"]
    starters = {d["id"]: d for d in decks if d.get("starter_granted")}

    def names(ids):
        return " and ".join((f"{n}× " if n > 1 else "") + escape(cards[cid]["name"])
                            for cid, n in Counter(ids).items())

    rows = []
    for key, title, cuts, adds in STARTER_SWAPS:
        starter = starters[key]
        counts, _ = validate_deck(starter, cards, factions)
        _, before = supply_odds(counts, cards)
        if len(cuts) != len(adds) or Counter(cuts) - counts or any(
                cards[k]["rarity"] != "common" or cards[k].get("subtype") != "supply_drop" for k in adds):
            raise ValueError(f"Outdated starter swaps for {key}")
        counts.subtract(cuts)
        counts.update(adds)
        name = starter["name"].split(" (")[0]
        draft = dict(starter, name=f"{name} · {title}",
                     cards=[dict(id=k, count=n) for k, n in counts.items() if n])
        updated, _ = validate_deck(draft, cards, factions)
        _, after = supply_odds(updated, cards)
        rows.append(
            '<div class="fac-deck">'
            f'<h4>{escape(name)} · {len(adds)} {"swap" if len(adds) == 1 else "swaps"}</h4>'
            f'<span>Up to {len(adds) * 2} Common shards</span>'
            f'<span>Drop in opening six &nbsp;{before:.1%}&nbsp;→&nbsp;{after:.1%}</span>'
            f'<p><b>Remove</b> {names(cuts)}.<br><b>Add</b> {names(adds)}.</p>'
            + deck_controls(draft, "Loading saves a new list and spends nothing.") + '</div>'
        )
    return "".join(rows)


def render_playbook(cards, factions):
    """Use the same legal lists for playtesting and the copyable faction guides."""
    decks = json.loads((ROOT / "tools/playbook.json").read_bytes())
    guides = {}
    for deck in decks:
        counts, points = validate_deck(deck, cards, factions)
        if not deck.get("guide"):
            continue
        faction = deck["primary_faction"]
        if faction in guides:
            raise ValueError(f"Duplicate featured deck for {faction}")
        drops, chance = supply_odds(counts, cards)
        guides[faction] = (
            f'<template id="guide-{escape(faction)}"><div class="fac-deck">'
            f'<h4>{escape(deck["name"])}</h4><span>{sum(counts.values())} cards · {points} pts · '
            f'{drops} supply {"drop" if drops == 1 else "drops"} · {chance:.1%} to open with one or more</span>'
            f'<p>{escape(deck["guide"])}</p>'
            + deck_controls(deck, "Load in Wardeck Architect. Ownership applies outside All-Access.")
            + '</div></template>'
        )
    if guides.keys() != factions.keys():
        raise ValueError("Each faction needs a featured deck")
    return "".join(guides.values())


def render_showcase(index: Path) -> None:
    """Use live card stats for both the foil gallery and faction selector."""
    project = (ROOT / "project.godot").read_text(encoding="utf-8")
    version = re.search(r'^config/version="([^"]+)"$', project, re.MULTILINE)
    if not version:
        raise ValueError("Missing game version in project.godot")
    data = ROOT / "data"
    cards = {c["id"]: c for c in json.loads((data / "cards.json").read_text(encoding="utf-8"))["cards"]}
    factions = {f["id"]: f for f in json.loads((data / "factions.json").read_text(encoding="utf-8"))["factions"]}
    template = (ROOT / "tools/web_card.html").read_text(encoding="utf-8")
    gallery = []
    for cid, accent in SIGNATURE_CARDS.items():
        card = cards[cid]
        faction = card["faction"]
        hqs = [c["name"] for c in cards.values() if c["card_type"] == "hq" and c["faction"] == faction]
        gallery.append(template.format(
            id=cid, accent=accent, faction=escape(faction), name=escape(card["name"]),
            hqs=escape(" / ".join(hqs)), resources=escape(" + ".join(factions[faction]["favored_resources"]).title()),
            symbol="✦" if card["rarity"] == "epic" else "★", tag=faction[:3].upper(),
            rarity_mark=rarity_mark(card["rarity"]),
            subtype=escape(card["subtype"].replace("_", " ").upper()), tier=card["tier"], deck_points=card["deck_points"],
            abilities=escape(" · ".join(card["abilities"]).replace("_", " ").upper()),
            attack=card["attack"], defense=card["defense"], hp=card["hp"],
        ))
    html = index.read_text(encoding="utf-8").replace("{{SIGNATURE_CARDS}}", "".join(gallery))
    pool = [card["rarity"] for card in cards.values() if card["card_type"] != "hq"]
    legend = "".join(f'<li>{rarity_mark(r)} {pool.count(r)}</li>' for r in RARITIES)
    html = html.replace("{{RARITY_SCALE}}", legend)
    html = html.replace("{{DECK_GUIDES}}", render_playbook(cards, factions))
    html = html.replace("{{STARTER_SWAPS}}", render_starter_swaps(cards, factions))
    html = html.replace("{{GAME_VERSION}}", escape(version[1]))
    index.write_text(html.replace("{{CARD_COUNT}}", str(len(cards))), encoding="utf-8")


def verify_and_stamp(site: Path) -> tuple[int, str]:
    """Check the fresh export and give the shell and game data matching cache keys."""
    site = site.resolve()
    play = site / "play"
    html = (play / "index.html").read_text(encoding="utf-8")
    config = re.search(r"const GODOT_CONFIG = (\{.*?\});", html)
    if not config or "$GODOT_" in html:
        raise ValueError("Missing Godot web shell substitutions")
    manifest = json.loads(config[1])
    sizes = manifest["fileSizes"]
    for filename, magic in (("index.pck", b"GDPC"), ("index.wasm", b"\0asm")):
        with (play / filename).open("rb") as stream:
            if stream.read(4) != magic or filename not in sizes:
                raise ValueError(f"Invalid {filename}")
    for filename, expected in sizes.items():
        actual = (play / filename).stat().st_size
        if actual != expected or not 0 < actual < 100 * 1024**2:
            raise ValueError(f"Unexpected size for {filename}: {actual} (manifest {expected})")
    # The engine loads audio worklets dynamically, outside the fileSizes manifest.
    for filename in ("index.audio.worklet.js", "index.audio.position.worklet.js"):
        script = play / filename
        if not script.is_file() or not script.stat().st_size:
            raise ValueError(f"Missing or empty {filename}")
    # This unencrypted export stores the student verbatim. A missing model would
    # silently select the heuristic AI and still pass a browser startup check.
    model = (ROOT / "data/neural_student.jmnet").read_bytes()
    with (play / "index.pck").open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as pack:
        if not model.startswith(b"JMNT") or pack.find(model) < 0:
            raise ValueError("Missing or stale neural_student.jmnet in index.pck")
        # The public gallery and share codes must match the playable catalog.
        for filename in ("cards.json", "factions.json"):
            if pack.find((ROOT / "data" / filename).read_bytes()) < 0:
                raise ValueError(f"Missing or stale {filename} in index.pck")
        revision = hashlib.sha256(pack).hexdigest()[:16]
    # Godot uses the request URL as the size lookup key for download progress.
    # Keep the engine filename stable while invalidating stale rules and weights.
    url = f"index.pck?v={revision}"
    manifest["mainPack"] = url
    sizes[url] = sizes.pop("index.pck")
    shell = html.replace(config[1], json.dumps(manifest, separators=(",", ":")), 1)
    (play / "index.html").write_text(shell, encoding="utf-8")
    for source in (site / "index.html", site / "styles.css", play / "index.html"):
        for url in LOCAL_URL.findall(source.read_text(encoding="utf-8")):
            parts = urlsplit(url)
            if parts.scheme or parts.netloc or not parts.path:
                continue
            target = (source.parent / parts.path).resolve()
            if site not in target.parents or not target.is_file() or not target.stat().st_size:
                raise ValueError(f"Broken link in {source.name}: {url}")
    return sum(sizes.values()), revision


def build() -> None:
    OUTPUT.parent.mkdir(exist_ok=True)
    (OUTPUT.parent / ".gdignore").touch()
    with tempfile.TemporaryDirectory(dir=OUTPUT.parent) as tmp:
        site = Path(tmp) / "site"
        shutil.copytree(
            ROOT / "docs", site,
            ignore=shutil.ignore_patterns(".gdignore", ".DS_Store", "fonts", "play"),
        )
        index = site / "index.html"
        render_showcase(index)
        fonts = site / "fonts"
        fonts.mkdir()
        sources = (site / "styles.css", ROOT / "tools/web_shell.html")
        names = {name for src in sources for name in FONT_URL.findall(src.read_text(encoding="utf-8"))}
        for filename in sorted(names):
            shutil.copyfile(ROOT / "assets/fonts" / filename, fonts / filename)
        (site / "play").mkdir()
        export = subprocess.run(
            [os.environ.get("GODOT_BIN", "godot"), "--headless", "--path", str(ROOT),
             "--export-release", "Web", str(site / "play/index.html")],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        # Godot can return zero even when a script or autoload failed to compile.
        if export.returncode or re.search(r"SCRIPT ERROR:|ERROR: (?:Failed|Cannot|Could not)", export.stdout):
            print(export.stdout)
            raise RuntimeError("Godot export failed")
        size, revision = verify_and_stamp(site)
        index.write_text(index.read_text(encoding="utf-8").replace(
            "{{DOWNLOAD_SIZE}}", f"{size / 1024**2:.1f} MiB"
        ).replace("{{PACK_REVISION}}", revision), encoding="utf-8")
        # Keep the last working site available until the new export passes.
        previous = Path(tmp) / "previous"
        if OUTPUT.exists():
            OUTPUT.rename(previous)
        try:
            site.rename(OUTPUT)
        except OSError:
            if previous.exists():
                previous.rename(OUTPUT)
            raise
        print(f"Verified {OUTPUT} ({size:,} bytes of game data)")


if __name__ == "__main__":
    build()
