# CLAUDE.md

Noncommercial open-source card shop sim in a GBA-like style. Godot 4.8
project in `engine/`; see README.md, docs/design.md (scope decisions: check before adding features) and docs/roadmap.md.

## Hard rules
- Never commit, publish, or paste ROMs, saves, or anything extracted from them
  (card names/text/art, dumped bytes, card databases, card scripts). Importer
  output goes to `packs/local/` only. Layout notes may describe offsets and
  structures, never contain dumped data.
- Exception: `packs/sets/` is a curated, frozen snapshot of historical set data
  (set codes/names, release dates, pack structure, printings as passcode + set
  number + rarity) and the historical TCG banlists (passcode + limit + date).
  It holds no card names, text or art. Regenerate it only with
  `tools/data/build_sets.py` / `build_banlists.py`, review the diff, and never
  fetch it at runtime.
- Card scripts (Project Ignis CardScripts) and engine card data derived from
  the community card database (BabelCDB) are fetched/built locally into the
  gitignored `card-scripts/`, `card-data/`, `engine-data/`. They are never
  committed, but release builds bundle the pool's scripts and engine data
  (maintainer decision 2026-12-23). See tools/scripts/.
- Keep third-party trademarks out of the project name, UI, branding, and
  screenshots. Factual references to supported dumps in importer docs are fine.
- Original assets only in `engine/assets/`.
- Project license is AGPL-3.0-or-later (forced by extern/ygopro-core). Don't
  add dependencies with incompatible licenses.

## Conventions
- Submodules in `extern/` are pinned and not modified; upgrade by moving the pin.
- Display: 384x216 base viewport, integer scaling, nearest filtering. Size UI
  around 80x80 card art and the 5x7 pixel font.
- Importer: Python 3, standard library only. Run with `python -I` when reading dumps.
- Run Godot headless for checks (no windows):
  `"C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" --headless --path engine ...`
- Tests: `--headless --path engine -s res://tests/run_tests.gd < /dev/null`
  (exit code = failures). Reference cards by passcode, never by name.
- Dev hooks (after `--`) use `user://dev_save.json`, never the real save;
  `--auto-days=<n> --speed=<x>` plays whole days unattended. See game.gd.

## Playtest reports
- The maintainer files bug reports in game (F9; F10 is the debug panel).
  At the start of a session run `python tools/dev/reports.py` and handle
  each new report: read report.json (message, where, errors, recent output)
  and look at screenshot.png; save.json is the game state (copy it to
  `user://dev_save.json` to reproduce with dev flags). Fix it or log it in
  docs/for-review.md, then archive it with `--done <id>`.
- Reports stay on this machine: screenshots can show art from the
  maintainer's dumps. Never commit or paste them anywhere public.
