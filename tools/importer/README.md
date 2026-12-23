# tools/importer

Builds **local packs** (see `docs/pack-format.md`) from game dumps you legally
own. Output goes to `packs/local/`, which is gitignored. Never commit, upload,
or share importer output, and never attach ROMs or extracted data to issues.

```sh
python tools/importer/importer.py scan roms/
```

## Target card pool

| dump | role |
|---|---|
| The Eternal Duelist Soul (USA) | early-era core set: card names, stats, small card art |
| Ultimate Masters: WCT 2006 (USA) | extends the pool through 2006 for late-game complexity |

The two are merged by **passcode**. Passcodes are also the key into the duel
engine's per-card scripts, so a card is duelable when its passcode has a script.

## Adding a ROM layout

1. `scan` the dump and add its game code and SHA-1 to `known_roms.json`.
2. Map the card table, name strings, stat fields, passcode table, and art
   (tiles + palette) offsets. Write the notes in `layouts/<key>.md`: offsets
   and structure descriptions only, no dumped bytes.
3. Implement `layouts/<key>.py` to emit `cards.json`, `boosters.json`, and `art/`.
   Optionally return `result["ui"]` ({name: (w, h, rows)}) for duel-screen
   graphics; they are written to `ui/<name>.png` with a `ui/ui.json` manifest.
   `result["ui_meta"]` ({key: JSON value}) adds non-image entries to that
   manifest, e.g. `"terrain_for": {passcode: terrain index}`.
