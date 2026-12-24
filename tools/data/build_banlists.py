#!/usr/bin/env python3
"""Maintainer tool: build the frozen TCG banlist snapshot, packs/sets/banlists.json.

    python tools/data/build_banlists.py            # show the diff, write nothing
    python tools/data/build_banlists.py --write    # overwrite the snapshot
    python tools/data/build_banlists.py --refresh  # refetch instead of using the cache

Players never run this; the committed snapshot is the source of truth. It
holds each historical TCG Forbidden & Limited list as an effective date plus
passcode -> copies allowed, for cards in the set snapshot. No card names.
See README.md next to this file. Standard library only.

Sources: the lists from YAML Yugi's limit-regulation data (Konami card ids),
and Konami id -> passcode from the YGOPRODeck API.
"""
from __future__ import annotations

import argparse
import json
import urllib.request
from pathlib import Path

from build_sets import printed_passcode

REPO = Path(__file__).resolve().parents[2]
CACHE = REPO / "packs" / "local" / ".cache"
OUT = REPO / "packs" / "sets" / "banlists.json"
LISTS_API = "https://api.github.com/repos/DawnbrandBots/yaml-yugi-limit-regulation/contents/data/tcg"
LISTS_RAW = "https://raw.githubusercontent.com/DawnbrandBots/yaml-yugi-limit-regulation/master/data/tcg/"
CARDINFO = "https://db.ygoprodeck.com/api/v7/cardinfo.php?misc=yes"
USER_AGENT = "card-shop-demake-importer"
# The game's era plus the first year of free play.
FIRST, LAST = "2002-03-01", "2006-12-31"


def get(url: str, cache_name: str, refresh: bool):
    path = CACHE / cache_name
    if refresh or not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=180) as res:
            data = res.read()
        json.loads(data)  # never cache a broken response
        path.write_bytes(data)
    return json.loads(path.read_text(encoding="utf-8"))


def pool() -> set[str]:
    """Passcodes printed in the set snapshot."""
    boosters = json.loads((REPO / "packs" / "sets" / "boosters.json").read_text(encoding="utf-8"))
    out = set()
    for b in boosters.get("boosters", []):
        out.update(str(c) for c in b.get("cards", []))
    return out


def build(refresh: bool) -> list[dict]:
    listing = get(LISTS_API, "lflists/index.json", refresh)
    dates = sorted(e["name"].removesuffix(".vector.json") for e in listing if e["name"].endswith(".vector.json")
                   and e["name"][:4].isdigit())
    cards = get(CARDINFO, "cardinfo_misc.json", refresh)["data"]
    by_konami = {}
    for c in cards:
        for m in c.get("misc_info", []):
            if m.get("konami_id"):
                by_konami[str(m["konami_id"])] = str(printed_passcode(c))
    known = pool()
    lists = []
    missing = 0
    for date in dates:
        if not (FIRST <= date <= LAST):
            continue
        reg = get(LISTS_RAW + date + ".vector.json", "lflists/%s.vector.json" % date, refresh)["regulation"]
        limits = {}
        for cid, n in reg.items():
            code = by_konami.get(str(cid))
            if code is None:
                missing += 1
            elif code in known:
                limits[code] = int(n)
        lists.append({"id": "tcg-" + date, "date": date, "limits": dict(sorted(limits.items()))})
    if missing:
        print("note: %d list entries had no passcode mapping" % missing)
    return lists


def diff(old: list[dict], new: list[dict]) -> None:
    old_by = {l["id"]: l for l in old}
    for l in new:
        o = old_by.pop(l["id"], None)
        if o is None:
            print("+ %s: %d cards" % (l["id"], len(l["limits"])))
            continue
        changed = {k for k in set(o["limits"]) | set(l["limits"]) if o["limits"].get(k) != l["limits"].get(k)}
        if changed:
            print("~ %s: %d changes" % (l["id"], len(changed)))
    for i in old_by:
        print("- %s" % i)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--write", action="store_true", help="overwrite packs/sets/banlists.json")
    ap.add_argument("--refresh", action="store_true", help="refetch instead of using the cache")
    args = ap.parse_args()
    lists = build(args.refresh)
    old = json.loads(OUT.read_text(encoding="utf-8")).get("banlists", []) if OUT.exists() else []
    diff(old, lists)
    for l in lists:
        counts = [list(l["limits"].values()).count(n) for n in (0, 1, 2)]
        print("  %s  forbidden %d  limited %d  semi %d" % (l["date"], *counts))
    if args.write:
        OUT.write_text(json.dumps({"format": 1, "banlists": lists}, indent=1) + "\n", encoding="utf-8", newline="\n")
        print("wrote", OUT.relative_to(REPO))
    else:
        print("dry run; pass --write to overwrite the snapshot")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
