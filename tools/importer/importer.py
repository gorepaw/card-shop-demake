#!/usr/bin/env python3
"""Build local card packs from the user's own legally obtained game dumps.

Output goes to packs/local/ (gitignored) and must never be committed or
distributed. Standard library only.

    python tools/importer/importer.py scan <file-or-dir> [...]
    python tools/importer/importer.py build <file-or-dir> [...] [--no-art]
"""
from __future__ import annotations

import argparse
import hashlib
import importlib
import json
import shutil
import sys
import time
import zlib
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gba  # noqa: E402

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
KNOWN = HERE / "known_roms.json"
LOCAL_PACKS = REPO / "packs" / "local"

GBA_EXTS = {".gba", ".agb", ".bin"}


@dataclass
class Dump:
    path: Path
    title: str
    game_code: str
    maker: str
    version: int
    size: int
    sha1: str
    crc32: str

    @classmethod
    def read(cls, path: Path) -> "Dump | None":
        data = path.read_bytes()
        if len(data) < 0xC0 or data[0xB2] != 0x96:  # 0x96 = GBA header fixed byte
            return None
        return cls(
            path=path,
            title=data[0xA0:0xAC].rstrip(b"\0").decode("ascii", "replace"),
            game_code=data[0xAC:0xB0].decode("ascii", "replace"),
            maker=data[0xB0:0xB2].decode("ascii", "replace"),
            version=data[0xBC],
            size=len(data),
            sha1=hashlib.sha1(data).hexdigest(),
            crc32=f"{zlib.crc32(data):08x}",
        )


def load_known() -> list[dict]:
    return json.loads(KNOWN.read_text(encoding="utf-8"))["roms"]


def match(dump: Dump, known: list[dict]) -> tuple[dict | None, str]:
    for entry in known:
        if dump.sha1 in entry.get("sha1", []):
            return entry, "exact"
    for entry in known:
        if entry.get("game_code") and entry["game_code"] == dump.game_code:
            return entry, "game code only (different revision or modified dump)"
    return None, "unknown"


def iter_files(targets: list[str]):
    for t in targets:
        p = Path(t)
        if p.is_dir():
            yield from sorted(f for f in p.rglob("*") if f.suffix.lower() in GBA_EXTS)
        elif p.is_file():
            yield p
        else:
            print(f"! not found: {t}", file=sys.stderr)


def cmd_scan(args) -> int:
    known = load_known()
    any_found = False
    for f in iter_files(args.targets):
        dump = Dump.read(f)
        if dump is None:
            continue
        any_found = True
        entry, how = match(dump, known)
        print(f"{f}")
        print(f"  header : {dump.title!r} code={dump.game_code} maker={dump.maker} v{dump.version}")
        print(f"  size   : {dump.size} bytes   sha1={dump.sha1}   crc32={dump.crc32}")
        if entry:
            print(f"  match  : {entry['key']} ({how}) - {entry.get('status', '')}")
        else:
            print("  match  : unsupported (open an issue with the header line and sha1 above)")
    if not any_found:
        print("no GBA dumps found")
    return 0


def load_layout(entry: dict):
    name = entry.get("layout")
    if not name:
        return None
    sys.path.insert(0, str(HERE))  # layouts do `import gba`
    return importlib.import_module(f"layouts.{name}")


def write_pack(entry: dict, result: dict, out: Path) -> None:
    if out.exists():
        shutil.rmtree(out)
    (out / "art").mkdir(parents=True)
    cards = result["cards"]
    for c in cards:
        if c["id"] in result.get("art", {}):
            c["art"] = f"art/{c['id']}.png"
    meta = {"format": 1, "id": entry["key"].replace("-", "_"), "name": entry["title"],
            "priority": entry.get("priority", 10), "source": "local"}
    dump = lambda name, obj: (out / name).write_text(json.dumps(obj, indent=1, ensure_ascii=False), encoding="utf-8")
    dump("pack.json", meta)
    dump("cards.json", {"cards": cards})
    dump("boosters.json", {"boosters": result.get("boosters", [])})
    if result.get("banlists"):
        dump("banlists.json", {"banlists": result["banlists"]})
    for cid, (w, h, rows) in result.get("art", {}).items():
        gba.write_png(out / "art" / f"{cid}.png", w, h, rows)
    if result.get("ui"):
        (out / "ui").mkdir()
        glyph_w = result.get("ui_glyph_w", {})
        manifest = {}
        for name, (w, h, rows) in result["ui"].items():
            gba.write_png(out / "ui" / f"{name}.png", w, h, rows)
            manifest[name] = {"w": w, "h": h}
            if name in glyph_w:
                manifest[name]["glyph_w"] = glyph_w[name]
        # Non-image entries (e.g. "terrain_for") go into the manifest as-is;
        # they have no PNG, so skin loaders skip them.
        manifest.update(result.get("ui_meta", {}))
        dump("ui/ui.json", manifest)


def cmd_build(args) -> int:
    known = load_known()
    built = 0
    for f in iter_files(args.targets):
        dump = Dump.read(f)
        if dump is None:
            continue
        entry, how = match(dump, known)
        if entry is None:
            print(f"skip {f.name}: unsupported dump")
            continue
        if how != "exact":
            print(f"warning: {f.name} matched {entry['key']} by game code only; extraction may be wrong")
        layout = load_layout(entry)
        if layout is None:
            print(f"skip {f.name}: no extractor for {entry['key']} yet")
            continue
        print(f"extracting {entry['key']} ...", flush=True)
        t0 = time.time()
        result = layout.extract(f.read_bytes(), with_art=not args.no_art)
        out = LOCAL_PACKS / entry["key"]
        write_pack(entry, result, out)
        print(f"  {len(result['cards'])} cards, {len(result.get('art', {}))} art, "
              f"{len(result.get('boosters', []))} boosters, {len(result.get('ui', {}))} ui -> {out}"
              f"  ({time.time() - t0:.0f}s)")
        built += 1
    if built:
        print("Local packs are for your own use only: never commit or share them.")
    return 0 if built else 1


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name, fn, help_ in (
        ("scan", cmd_scan, "identify supported dumps"),
        ("build", cmd_build, "extract local packs to packs/local/"),
    ):
        sp = sub.add_parser(name, help=help_)
        sp.add_argument("targets", nargs="+", help="dump files or folders to search")
        if name == "build":
            sp.add_argument("--no-art", action="store_true", help="skip card art (much faster)")
        sp.set_defaults(fn=fn)
    args = ap.parse_args(argv)
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
