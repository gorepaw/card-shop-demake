#!/usr/bin/env python3
"""Fetch the card effect scripts the rules engine runs, into card-scripts/.

The scripts (Project Ignis CardScripts, AGPL-3.0) are third-party and stay
local: card-scripts/ is gitignored and never committed or redistributed by
this repo. They're pinned to a commit tested against the core pinned in
extern/ygopro-core; move both pins together.

It also fetches the engine's system strings (Project Ignis Distribution,
config/strings.conf) into card-data/, likewise local-only, for prompt text.

Usage:  python tools/scripts/fetch_card_scripts.py [--dest card-scripts]
Needs git on PATH. Standard library only.
"""
import argparse
import pathlib
import subprocess
import sys
import urllib.request

REPO = "https://github.com/ProjectIgnis/CardScripts"
PIN = "3a7e05ff5dee3d1ffec088834a2d5bd16acd1408"   # 2026-12-23, works with ygopro-core e7f3e9b
STRINGS_PIN = "54a6e2395c532648ff762540e9615319fac4f51b"   # Distribution, 2026-12-23
STRINGS_URL = f"https://raw.githubusercontent.com/ProjectIgnis/Distribution/{STRINGS_PIN}/config/strings.conf"


def git(*args, cwd=None):
    subprocess.run(["git", *args], cwd=cwd, check=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dest", default=str(pathlib.Path(__file__).resolve().parents[2] / "card-scripts"))
    args = ap.parse_args(argv)
    dest = pathlib.Path(args.dest)
    if not (dest / ".git").exists():
        dest.mkdir(parents=True, exist_ok=True)
        git("init", "-q", cwd=dest)
        git("remote", "add", "origin", REPO, cwd=dest)
    git("fetch", "-q", "--depth", "1", "origin", PIN, cwd=dest)
    git("checkout", "-q", "--detach", PIN, cwd=dest)
    print(f"card scripts at {PIN[:10]} in {dest}")
    data_dir = dest.parent / "card-data"
    data_dir.mkdir(exist_ok=True)
    with urllib.request.urlopen(STRINGS_URL, timeout=60) as r:
        (data_dir / "strings.conf").write_bytes(r.read())
    print(f"system strings at {STRINGS_PIN[:10]} in {data_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
