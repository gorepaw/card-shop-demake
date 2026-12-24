# Needs a decision from the maintainer

Things the code works around for now but someone has to decide. Newest first.

- **ROM audio extraction is blocked.** Both ROMs use Konami's in-house
  sound driver (credited as "GUN" in some games' credits). Unlike the common
  Nintendo driver it has no public format notes, player or ripper, so
  extracting its music means reverse-engineering the sequencer: a research
  project of its own. What's built instead: the `Audio` system with
  override folders (`packs/local/audio/<name>.ogg|wav` beats the built-in
  file), so a future extractor, or players' own files, drop straight in.
  Options: (a) leave it at overrides (players can add their own files);
  (b) research the driver later as its own task.
- **Fallback audio is original, not third-party CC0.** CLAUDE.md says
  `engine/assets/` holds original assets only, so instead of downloading
  CC0 packs I generated an original chiptune set (two music loops, three
  jingles, thirteen effects) with `tools/art/gen_audio.py`, CC0 like the
  art. If you'd rather use packs such as Kenney's, CLAUDE.md needs an
  exception for credited CC0 files (for example `engine/assets/cc0/` with a
  CREDITS file).

# Decided

Maintainer answers from 2026-12-23. Kept here until each is built.

All built (web and Android builds, ante, procedural regulars, $3.99 packs,
banlist snapshot, structure deck copies, committed presets, audio).

