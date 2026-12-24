#!/usr/bin/env python3
"""Maintainer tool: build the frozen TCG set snapshot in packs/sets/.

    python tools/data/build_sets.py            # show the diff, write nothing
    python tools/data/build_sets.py --write    # overwrite the snapshot
    python tools/data/build_sets.py --refresh  # refetch instead of using the cache

Players never run this; the committed snapshot is the source of truth.
Only passcodes, rarities, set numbers and product facts are written: no card
names, text or art. See README.md next to this file. Standard library only.
"""
from __future__ import annotations

import argparse
import json
import re
import urllib.parse
import urllib.request
from collections import Counter
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CACHE = REPO / "packs" / "local" / ".cache"
OUT = REPO / "packs" / "sets"
API = "https://db.ygoprodeck.com/api/v7/"
USER_AGENT = "card-shop-demake-importer"

# Explicit selection, so upstream additions never change the snapshot silently.
# (product id, API set name, product type, template)
SELECTION = [(i, n, "booster", "core") for i, n in (
    ("LOB", "Legend of Blue Eyes White Dragon"), ("MRD", "Metal Raiders"), ("MRL", "Magic Ruler"),
    ("PSV", "Pharaoh's Servant"), ("LON", "Labyrinth of Nightmare"), ("LOD", "Legacy of Darkness"),
    ("PGD", "Pharaonic Guardian"), ("MFC", "Magician's Force"), ("DCR", "Dark Crisis"),
    ("IOC", "Invasion of Chaos"), ("AST", "Ancient Sanctuary"), ("SOD", "Soul of the Duelist"),
    ("RDS", "Rise of Destiny"), ("FET", "Flaming Eternity"), ("TLM", "The Lost Millennium"),
    ("CRV", "Cybernetic Revolution"), ("EEN", "Elemental Energy"), ("SOI", "Shadow of Infinity"),
)] + [(i, n, "special_booster", "reprint") for i, n in (
    ("DB1", "Dark Beginning 1"), ("DR1", "Dark Revelation Volume 1"),
    ("DB2", "Dark Beginning 2"), ("DR2", "Dark Revelation Volume 2"),
)] + [(i, n, "special_booster", "duelist") for i, n in (
    ("DP1", "Duelist Pack: Jaden Yuki"), ("DP2", "Duelist Pack: Chazz Princeton"),
)] + [(i, n, "starter", "starter") for i, n in (
    ("SDY", "Starter Deck: Yugi"), ("SDK", "Starter Deck: Kaiba"), ("SDJ", "Starter Deck: Joey"),
    ("SDP", "Starter Deck: Pegasus"), ("SYE", "Starter Deck: Yugi Evolution"),
    ("SKE", "Starter Deck: Kaiba Evolution"),
)] + [(i, n, "structure", "structure") for i, n in (
    ("SD1", "Structure Deck: Dragon's Roar"), ("SD2", "Structure Deck: Zombie Madness"),
    ("SD3", "Structure Deck: Blaze of Destruction"), ("SD4", "Structure Deck: Fury from the Deep"),
    ("SD5", "Structure Deck: Warrior's Triumph"), ("SD6", "Structure Deck: Spellcaster's Judgment"),
)] + [(i, n, "tin", "tin") for i, n in (
    ("BPT-2002", "Booster Pack Collectors Tins 2002"), ("BPT-2003", "Collectible Tins 2003"),
    ("CT1", "Collectible Tins 2004"), ("CT2", "Collectible Tins 2005"),
)] + [(i, n, "special_booster", "special_edition") for i, n in (
    ("IOC-SE", "Invasion of Chaos: Special Edition"), ("RDS-SE", "Rise of Destiny: Special Edition"),
    ("TLM-SE", "The Lost Millennium: Special Edition"), ("EEN-SE", "Elemental Energy: Special Edition"),
)]

# Booster packs found inside tins (only CT2 is sourced; the rest are estimates).
TIN_PACKS = {
    "BPT-2002": ["LOB", "LOB", "MRD", "MRD", "MRL"],
    "BPT-2003": ["LOB", "MRD", "PSV", "LON", "LOD"],
    "CT1": ["PGD", "MFC", "DCR", "IOC", "AST"],
    "CT2": ["SOD", "RDS", "FET", "DB1", "DR1"],
}

# US cents. Estimates, see README.
MSRP = {"core": 399, "reprint": 499, "duelist": 299, "starter": 999, "structure": 1099,
        "tin": 1999, "special_edition": 1299}

RARITY = {
    "Common": "common", "Rare": "rare", "Super Rare": "super", "Ultra Rare": "ultra",
    "Secret Rare": "secret", "Prismatic Secret Rare": "secret", "Ultimate Rare": "ultimate",
    "Ghost Rare": "ghost", "Gold Rare": "gold", "Short Print": "short_print",
    "Super Short Print": "super_short_print", "Normal Parallel Rare": "parallel",
    "Super Parallel Rare": "parallel", "Ultra Parallel Rare": "parallel",
}
ORDER = ["common", "short_print", "super_short_print", "rare", "super", "ultra",
         "secret", "ultimate", "ghost", "gold", "parallel"]
COMMONS = ("common", "short_print", "super_short_print")
SP_FACTOR = {"common": 100, "short_print": 75, "super_short_print": 40}


def fetch(endpoint: str, refresh: bool):
    path = CACHE / endpoint.replace(".php", ".json")
    if refresh or not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(API + endpoint, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=120) as res:
            data = res.read()
        json.loads(data)  # never cache a broken response
        path.write_bytes(data)
    return json.loads(path.read_text(encoding="utf-8"))


YUGIPEDIA = "https://yugipedia.com/api.php?action=query&prop=revisions&rvprop=content&rvslots=main&format=json&titles="


def deck_copies(name: str, refresh: bool) -> dict[str, int]:
    """Copy counts by set number for a fixed deck, from its Yugipedia set card
    list (TCG-EN). Only numbers and quantities are read."""
    page = "Set_Card_Lists:" + name.replace(" ", "_") + "_(TCG-EN)"
    path = CACHE / "yugipedia" / (re.sub(r"[^A-Za-z0-9]+", "_", name) + ".json")
    if refresh or not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(YUGIPEDIA + urllib.parse.quote(page), headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=120) as res:
            data = res.read()
        json.loads(data)
        path.write_bytes(data)
    pages = json.loads(path.read_text(encoding="utf-8"))["query"]["pages"]
    text = next(iter(pages.values()))["revisions"][0]["slots"]["main"]["*"]
    default = int((re.search(r"\|qty=(\d+)", text) or [None, 1])[1])
    out = {}
    for line in text.splitlines():
        m = re.match(r"^([A-Z0-9]+-[A-Z]*\d+);", line)
        if m:
            fields = [f.strip() for f in line.split("//")[0].split(";")]
            out[m[1]] = int(fields[4]) if len(fields) > 4 and fields[4].isdigit() else default
    return out


def printed_passcode(card: dict) -> int:
    """Upstream keys some cards by an alternate-art id one above the passcode."""
    images = {i["id"] for i in card.get("card_images", [])}
    return card["id"] - 1 if card["id"] - 1 in images else card["id"]


def region(set_code: str) -> int:
    """0 = North American numbering (LOB-001), 1 = -EN, 2 = anything else."""
    tail = set_code.partition("-")[2]
    if tail[:1].isdigit():
        return 0
    return 1 if tail.startswith("EN") else 2


def number(set_code: str) -> int | None:
    m = re.search(r"(\d+)$", set_code)
    return int(m.group(1)) if m and "-" in set_code else None


def select_printings(entries: list[tuple[int, str, str]], unmapped: set) -> list[list[str]]:
    """entries: (passcode, set number, API rarity) for one set, all regions."""
    primary = min(region(e[1]) for e in entries)
    chosen = [e for e in entries if region(e[1]) == primary]
    # A hole in the primary numbering is a missing database entry: fill it from
    # another region, but never add more cards than there are holes.
    numbers = {number(e[1]) for e in chosen}
    holes = len(set(range(min(numbers), max(numbers) + 1)) - numbers)
    have = {e[0] for e in chosen}
    for e in sorted(entries, key=lambda e: (region(e[1]), e[1])):
        if holes and e[0] not in have:
            chosen.append(e)
            have.add(e[0])
            holes -= 1

    # Drop malformed duplicates (other prefix or digit count than the set's norm)
    # of cards that also have a well-formed entry.
    def shape(set_code: str) -> tuple[str, int]:
        prefix, _, tail = set_code.partition("-")
        return prefix, len(re.sub(r"\D", "", tail))

    usual = Counter(shape(e[1]) for e in chosen).most_common(1)[0][0]
    formed = {e[0] for e in chosen if shape(e[1]) == usual}
    chosen = [e for e in chosen if shape(e[1]) == usual or e[0] not in formed]

    found: dict[tuple[int, str], str] = {}
    for code, set_code, api_rarity in sorted(chosen, key=lambda e: (region(e[1]), e[1])):
        rarity = RARITY.get(api_rarity)
        if rarity is None:
            unmapped.add(api_rarity)
            continue
        found.setdefault((code, rarity), set_code)
    # The database lists some cards as both common and (super) short print.
    for code, rarity in list(found):
        if rarity in COMMONS:
            rarest = max((r for c, r in found if c == code and r in COMMONS), key=COMMONS.index)
            if rarity != rarest:
                del found[(code, rarity)]
    ordered = sorted(found.items(), key=lambda kv: (kv[1], ORDER.index(kv[0][1])))
    return [[str(code), rarity, set_code] for (code, rarity), set_code in ordered]


def slots(template: str, date: str, printings: list) -> list[dict]:
    count = {r: sum(1 for p in printings if p[1] == r) for r in ORDER}
    if template in ("tin", "special_edition"):
        return [{"count": 1, "weights": {r: n for r, n in count.items() if n}}]
    per_pack = {"core": 9, "reprint": 12, "duelist": 5}[template]
    commons = {r: count[r] * SP_FACTOR[r] for r in COMMONS if count[r]}
    # Per-pack chance of each foil, out of 1000.
    foil = {"super": 200, "ultra": 83}
    if count["secret"]:
        foil["secret"] = 32
    if count["ultimate"]:
        foil["ultimate"] = 42
    foil = {r: w for r, w in foil.items() if count[r]}
    last = {"rare": 1000 - sum(foil.values()), **foil}
    return [{"count": per_pack - 1, "weights": commons}, {"count": 1, "weights": last}]


def build(refresh: bool) -> tuple[list[dict], dict, set]:
    sets = fetch("cardsets.php", refresh)
    cards = fetch("cardinfo.php", refresh)["data"]
    by_name = {s["set_name"]: s for s in sets}
    per_set: dict[str, list] = {}
    passcodes = {c["id"]: printed_passcode(c) for c in cards}
    for c in cards:
        for p in c.get("card_sets", []):
            per_set.setdefault(p["set_name"], []).append((passcodes[c["id"]], p["set_code"], p["set_rarity"]))
    boosters, official, unmapped = [], {}, set()
    for pid, name, ptype, template in SELECTION:
        if name not in by_name or name not in per_set:
            raise SystemExit(f"set missing upstream: {name}")
        info = by_name[name]
        printings = select_printings(per_set[name], unmapped)
        codes = list(dict.fromkeys(p[0] for p in printings))
        b = {"id": pid, "name": name, "set_code": info["set_code"], "release_date": info["tcg_date"],
             "product_type": ptype, "msrp": MSRP[template], "wholesale": MSRP[template] * 60 // 100}
        if template in ("starter", "structure"):
            size = 50 if template == "starter" else 40
            b.update(cards_per_pack=size, fixed=True)
            if len(codes) != size:
                # The card database has no copy counts: take them from the
                # deck's set list, by set number.
                by_number = deck_copies(name, refresh)
                copies = {p[0]: by_number.get(p[2], 1) for p in printings if by_number.get(p[2], 1) > 1}
                if sum(copies.get(c, 1) for c in codes) == size:
                    b["copies"] = dict(sorted(copies.items()))
                else:
                    b["contents_complete"] = False
        else:
            pack_slots = slots(template, info["tcg_date"], printings)
            b.update(cards_per_pack=sum(s["count"] for s in pack_slots), slots=pack_slots)
            if template == "tin":
                b["bonus_packs"] = TIN_PACKS[pid]
            elif template == "special_edition":
                b["bonus_packs"] = [pid.split("-")[0]] * 3
        b.update(cards=codes, printings=printings)
        boosters.append(b)
        official[pid] = int(info["num_of_cards"])
    boosters.sort(key=lambda b: (b["release_date"], b["id"]))
    return boosters, official, unmapped


def render(boosters: list[dict]) -> str:
    """JSON with one card or printing per line, so git diffs stay readable."""
    def one(b: dict) -> str:
        lines = []
        for key, value in b.items():
            if key in ("cards", "printings"):
                body = ",\n".join("    " + json.dumps(v) for v in value)
                lines.append(f'   "{key}": [\n{body}\n   ]')
            else:
                lines.append(f'   "{key}": {json.dumps(value)}')
        return "  {\n" + ",\n".join(lines) + "\n  }"
    return '{\n "boosters": [\n' + ",\n".join(map(one, boosters)) + "\n ]\n}\n"


def diff(old: list[dict], new: list[dict]) -> None:
    a = {b["id"]: b for b in old}
    b = {x["id"]: x for x in new}
    for pid in sorted(a.keys() - b.keys()):
        print(f"- product {pid}")
    for pid in sorted(b.keys() - a.keys()):
        print(f"+ product {pid} ({len(b[pid]['printings'])} printings)")
    changes = 0
    for pid in sorted(a.keys() & b.keys()):
        # A printing is (passcode, set number, rarity).
        before = {(p[0], p[2], p[1]) for p in a[pid]["printings"]}
        after = {(p[0], p[2], p[1]) for p in b[pid]["printings"]}
        gone, came = before - after, after - before
        changed = {x[:2] for x in gone} & {x[:2] for x in came}
        for code, setnum in sorted(changed):
            was = sorted(x[2] for x in gone if x[:2] == (code, setnum))
            now = sorted(x[2] for x in came if x[:2] == (code, setnum))
            print(f"~ {pid} {setnum} {code}: {'/'.join(was)} -> {'/'.join(now)}")
        for sign, group in (("-", gone), ("+", came)):
            for code, setnum, rarity in sorted(x for x in group if x[:2] not in changed):
                print(f"{sign} {pid} {setnum} {code} {rarity}")
        fields = [k for k in sorted(a[pid].keys() | b[pid].keys())
                  if k not in ("cards", "printings") and a[pid].get(k) != b[pid].get(k)]
        if fields:
            print(f"~ {pid} fields: {', '.join(fields)}")
        changes += len(gone) + len(came) + len(fields)
    if changes == 0 and a.keys() == b.keys():
        print("no changes against the existing snapshot")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--write", action="store_true", help="overwrite packs/sets/")
    ap.add_argument("--refresh", action="store_true", help="refetch upstream data")
    args = ap.parse_args()
    boosters, official, unmapped = build(args.refresh)

    path = OUT / "boosters.json"
    old = json.loads(path.read_text(encoding="utf-8"))["boosters"] if path.exists() else []
    diff(old, boosters)

    print(f"{len(boosters)} products, {len({c for b in boosters for c in b['cards']})} cards, "
          f"{sum(len(b['printings']) for b in boosters)} printings")
    for b in boosters:
        numbers = {number(p[2]) for p in b["printings"]}
        holes = sorted(set(range(min(numbers), max(numbers) + 1)) - numbers)
        n = len(b["cards"])
        if n != official[b["id"]] or holes:
            print(f"  count {b['id']}: {n} cards, upstream num_of_cards {official[b['id']]}"
                  + (f", numbering holes {holes}" if holes else ""))
    if unmapped:
        print(f"UNMAPPED rarities (skipped): {sorted(unmapped)}")

    if not args.write:
        print("dry run; pass --write to overwrite the snapshot")
        return 0
    OUT.mkdir(parents=True, exist_ok=True)
    meta = {"format": 1, "id": "sets", "name": "TCG sets 2002-2006", "priority": 5, "source": "original"}
    (OUT / "pack.json").write_text(json.dumps(meta, indent=1) + "\n", encoding="utf-8", newline="\n")
    path.write_text(render(boosters), encoding="utf-8", newline="\n")
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
