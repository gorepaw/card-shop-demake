# Needs a decision from the maintainer

Things the code works around for now but someone has to decide. Newest first.

Nothing open right now.

# Decided

Maintainer answers from 2026-12-23. Kept here until each is built.

- **Regulars: procedural per save.** Each new game generates its regulars
  (original names, look, tier, favourite archetypes); more appear as
  reputation grows, some drift away when loyalty drops. Replaces the six
  placeholders.
- **Banlists: curated snapshot.** Commit the real TCG lists (passcode + limit
  + effective date) as a frozen snapshot built once from public records, like
  `packs/sets/`, and stop reading lists from the dump.
- **Structure decks: fill copy counts** (passcode + count) as curated
  overrides in `tools/data/`, regenerate the snapshot, review the diff.
- **Platforms: web first** (Emscripten build of the duel engine), Android
  after.
- **Audio: ROM audio plus a CC0 fallback.** The importer extracts the ROM's
  music and sound effects into `packs/local/` (never committed); CC0 packs,
  credited, cover play without a ROM and shop sounds the ROM lacks.
