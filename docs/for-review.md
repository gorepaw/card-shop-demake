# Needs a decision from the maintainer

Things the code works around for now but someone has to decide. Newest first.

Nothing open right now.

# Decided

Maintainer answers from 2026-12-23. Kept here until each is built.

All built (web and Android builds, ante, procedural regulars, $3.99 packs,
banlist snapshot, structure deck copies, committed presets, audio).

- **ROM audio: a research task for later.** Reverse-engineering the ROMs'
  undocumented sound driver is its own future project (see roadmap,
  Later). Until then, same-named files in `packs/local/audio/` override
  the built-in sounds.
- **Fallback audio: keep the original generated set** from
  `tools/art/gen_audio.py`; no third-party CC0 packs.

