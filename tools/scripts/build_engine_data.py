#!/usr/bin/env python3
"""Build engine-data/engine_cards.json: what the rules engine needs per card.

Reads the community card database (Project Ignis BabelCDB, fetched locally
into card-data/; see --help) and keeps only cards in this game's pool:
passcodes in packs/sets plus every pack in packs/local/. For each it stores
the engine's card data (type bits, stats, race, attribute, archetype
setcodes), the Goat-format variant if CardScripts has one, and the list of
script files to bundle into release builds.

engine-data/ is gitignored: it's derived from third-party data and ships
only inside release builds (see engine/addons/pack_bundler).

Usage:
  git clone --depth 1 https://github.com/ProjectIgnis/BabelCDB card-data
  python tools/scripts/fetch_card_scripts.py
  python -I tools/scripts/build_engine_data.py
Standard library only.
"""
import json
import pathlib
import re
import sqlite3
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
TYPE_TOKEN = 0x4000


def pool_passcodes():
    pool = set()
    sets = json.loads((ROOT / "packs/sets/boosters.json").read_text(encoding="utf-8"))
    for b in sets["boosters"]:
        for pr in b.get("printings", []):
            pool.add(int(pr[0]))
    for cards in (ROOT / "packs/local").glob("*/cards.json"):
        for c in json.loads(cards.read_text(encoding="utf-8")).get("cards", []):
            if c.get("passcode") is not None:
                pool.add(int(c["passcode"]))
    return pool


def setcodes(packed):
    out = []
    for i in range(4):
        v = (packed >> (16 * i)) & 0xFFFF
        if v:
            out.append(v)
    return out


def rows(db):
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    for r in con.execute("select id, alias, setcode, type, atk, def, level, race, attribute, category from datas"):
        yield r
    con.close()


def entry(r):
    cid, alias, setcode, typ, atk, df, level, race, attr, category = r
    return {"alias": alias, "setcodes": setcodes(setcode), "type": typ, "attack": atk, "defense": df,
            "level": level & 0xFF, "lscale": (level >> 24) & 0xFF, "rscale": (level >> 16) & 0xFF,
            "race": race, "attribute": attr, "category": category or 0}


def main():
    data_dir = ROOT / "card-data"
    scripts = ROOT / "card-scripts"
    if not (data_dir / "cards.cdb").exists() or not scripts.exists():
        print(__doc__)
        return 1
    pool = pool_passcodes()
    cards, goat = {}, {}
    tokens = {}
    for r in rows(data_dir / "cards.cdb"):
        if r[0] in pool:
            cards[str(r[0])] = entry(r)
        elif r[3] & TYPE_TOKEN:
            tokens[r[0]] = r
    for r in rows(data_dir / "goat-entries.cdb"):
        if r[1] in pool:
            goat[str(r[1])] = r[0]
            cards[str(r[0])] = entry(r)
    files = sorted(p.name for p in scripts.glob("*.lua"))
    for cid in cards:
        for sub in ("goat", "official"):
            if (scripts / sub / f"c{cid}.lua").exists():
                files.append(f"{sub}/c{cid}.lua")
                break
    # Tokens a bundled script creates: without their entries the core gives
    # them type 0 and no stats.
    n_tokens = 0
    for f in files:
        text = (scripts / f).read_text(encoding="utf-8", errors="replace")
        for code in {int(m) for m in re.findall(r"\b\d{5,9}\b", text)}:
            if code in tokens and str(code) not in cards:
                cards[str(code)] = entry(tokens[code])
                n_tokens += 1
    # scripts often name their token as the card's own id + 1 (or + 2...)
    for code in list(tokens):
        if str(code) not in cards and any(str(code - k) in cards for k in range(1, 5)):
            cards[str(code)] = entry(tokens[code])
            n_tokens += 1
    # Prompt text: each card's effect strings (str1..str16) and the engine's
    # system strings.
    for db in ("cards.cdb", "goat-entries.cdb"):
        con = sqlite3.connect(f"file:{data_dir / db}?mode=ro", uri=True)
        cols = ", ".join(f"str{i}" for i in range(1, 17))
        for row in con.execute(f"select id, {cols} from texts"):
            e = cards.get(str(row[0]))
            if e is not None:
                strs = [x or "" for x in row[1:]]
                while strs and not strs[-1]:
                    strs.pop()
                if strs:
                    e["strings"] = strs
        con.close()
    system = {}
    conf = data_dir / "strings.conf"
    if conf.exists():
        for line in conf.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("!system "):
                code, _, text = line[8:].partition(" ")
                if code.isdigit():
                    system[code] = text.strip()
    out_dir = ROOT / "engine-data"
    out_dir.mkdir(exist_ok=True)
    out = {"format": 1, "cards": cards, "goat": goat, "scripts": files, "system": system}
    (out_dir / "engine_cards.json").write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8")
    missing = len(pool - {int(k) for k in cards})
    print(f"pool {len(pool)}  engine cards {len(cards)} (goat variants {len(goat)})  "
          f"tokens {n_tokens}  system strings {len(system)}  scripts {len(files)}  pool cards not in database {missing}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
