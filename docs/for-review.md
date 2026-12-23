# Needs a decision from the maintainer

Things the code works around for now but someone has to decide. Newest first.

## How players get card scripts
Duels need Project Ignis CardScripts (AGPL-3.0, one Lua file per card).
Developers fetch them with `tools/scripts/fetch_card_scripts.py` into the
gitignored `card-scripts/`. Players need them too, and the design says no
online features. Options: the player downloads a zip and points the game at
it (like ROM import); an opt-in one-time download from the title screen; or
bundling them in releases (license-compatible, but they contain card names,
which the repo rules keep out).

## Archetype codes and Goat-specific scripts
Some cards check archetype membership ("setcodes"), and CardScripts' `goat/`
folder holds Goat-era rulings under their own IDs. Both are mapped only in
the community card database (BabelCDB `.cdb`, SQLite). The ROMs don't have
this. Fetching that database locally (gitignored, like the scripts) and
extracting just setcodes and Goat aliases would fill the gap. OK to fetch?

## Historical banlists
The game uses the banlists from the user's WC2006 dump, mapped to dates by
hand in `engine/scripts/core/banlists.gd` (`DATED`). The mapping is a guess:
the ROM has no dates, and inferring them from set coverage is unreliable.
The four unnamed lists in the dump are unused, so nothing is restricted
before 2003-01. Options:
- Keep the ROM lists and confirm the dates by hand.
- Commit a curated banlist snapshot (passcode + limit + date, like
  `packs/sets/`) and stop reading lists from the dump.

## Structure deck contents
The snapshot has no copy counts for structure decks, so fixed decks are not
sealed products yet. They need hand-filling (passcode + count).

## Set data source terms
`packs/sets/` was built from a public card database's API (credited in
`tools/data/README.md`). Its redistribution terms are unclear; the snapshot
holds only historical facts, but confirm that's acceptable.

## Default pack price
`packs/default` (the 12 original cards used without a dump) still has an
msrp of $1.00; most real boosters are $3.99 in the snapshot.

## Export templates
Godot export templates for 4.8 aren't installed, so no builds have been made
(about 1 GB from the official Godot site). Until they are: the native file
picker on the title screen is untested (drag-and-drop and the import itself
are tested). Bundling packs/default + packs/sets into exports is done (the
pack_bundler editor plugin) and checked with a headless `--export-pack`.

`engine/export_presets.cfg` (Windows + Web presets, excluding tests/) exists
locally but `.gitignore` excludes it, as is common because presets can hold
signing passwords. Ours holds none: commit it, or keep it local?

## Audio
No sound yet. Needs a source: original chiptune, CC0 packs, or a contributor.

## Story and the regulars' cast
The campaign needs an outline: the protagonist's backstory, the named
regulars, the arc across the release calendar. Six placeholder regulars
exist in `engine/scripts/shop/regulars.gd` (two kids, two competitive
players, a collector, a parent) with one-line personalities. Their names,
looks and lines are stand-ins: replace or confirm them.
