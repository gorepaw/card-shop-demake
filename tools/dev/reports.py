#!/usr/bin/env python3
"""List and archive in-game bug reports (F9 in the game).

The game writes each report to <user data>/bug_reports/<time>/ with
report.json, save.json and screenshot.png. This finds them for every place
the game keeps user data on this machine and prints the new ones.

  python tools/dev/reports.py            # new reports, newest last
  python tools/dev/reports.py --all      # include archived ones
  python tools/dev/reports.py --done ID  # archive a handled report (moves it to _done/)

Standard library only. Reports stay on this machine; they can hold a save,
a screenshot of the game (with art from your own dumps) and file paths, so
never paste them anywhere public.
"""
import argparse
import json
import os
import shutil
import sys
from pathlib import Path

NAME = "Card Shop Demake"


def report_roots():
    roots = []
    appdata = os.environ.get("APPDATA")
    if appdata:
        roots.append(Path(appdata) / "Godot" / "app_userdata" / NAME / "bug_reports")
        roots.append(Path(appdata) / NAME / "bug_reports")
    home = Path.home()
    roots.append(home / ".local" / "share" / "godot" / "app_userdata" / NAME / "bug_reports")
    roots.append(home / "Library" / "Application Support" / "Godot" / "app_userdata" / NAME / "bug_reports")
    steam = Path("C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/editor_data/app_userdata")
    roots.append(steam / NAME / "bug_reports")
    return [r for r in roots if r.is_dir()]


def find(include_done):
    found = []
    for root in report_roots():
        dirs = [d for d in root.iterdir() if d.is_dir() and not d.name.startswith("_")]
        if include_done and (root / "_done").is_dir():
            dirs += [d for d in (root / "_done").iterdir() if d.is_dir()]
        found += dirs
    return sorted(found, key=lambda d: d.name)


def show(d):
    try:
        r = json.loads((d / "report.json").read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        print(f"== {d.name}  (unreadable report.json: {e})")
        return
    print(f"== {d.name}  build {r.get('build', '?')}  {r.get('platform', '?')}")
    print(f"   {d}")
    print("   message: " + r.get("message", "").replace("\n", "\n            "))
    shop = r.get("shop") or {}
    if shop:
        where = f"{shop.get('phase', '')} {shop.get('clock', '')} mode={shop.get('mode') or '-'}"
        menu = shop.get("menu")
        if menu:
            where += f"  menu '{menu.get('title', '')}' row {menu.get('index')}"
        print("   where: " + where)
        duel = shop.get("duel")
        if duel:
            print(f"   duel: turn {duel.get('turn')} {duel.get('phase')} status '{duel.get('status', '')}'")
    errs = r.get("errors") or []
    if errs:
        print(f"   errors ({r.get('error_count', len(errs))}):")
        for e in errs[-5:]:
            print("     " + e)
    extras = [f for f in ("screenshot.png", "save.json") if (d / f).exists()]
    if extras:
        print("   files: " + ", ".join(extras))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--all", action="store_true", help="include archived reports")
    ap.add_argument("--done", metavar="ID", help="archive this report (folder name)")
    a = ap.parse_args()
    if a.done:
        for d in find(False):
            if d.name == a.done:
                dest = d.parent / "_done"
                dest.mkdir(exist_ok=True)
                shutil.move(str(d), str(dest / d.name))
                print(f"archived {d.name}")
                return 0
        print(f"no new report named {a.done}", file=sys.stderr)
        return 1
    reports = find(a.all)
    if not reports:
        print("No new bug reports." if not a.all else "No bug reports.")
        return 0
    for d in reports:
        show(d)
    print(f"\n{len(reports)} report(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
