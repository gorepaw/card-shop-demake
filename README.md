# Card Shop Demake (working title)

A noncommercial, open-source card shop sim in a 32-bit handheld style:
stock shelves, price singles, open boosters, run tournament nights, and duel
customers at the counter.

**This repository contains no game ROMs, card art, card text, or other
third-party copyrighted assets, and never will.** It ships an engine, original
assets, and a small original placeholder card set. Players who want other card
data build a *local pack* from game files they legally own, using the
importer in `tools/importer/`. Local packs are never committed or distributed.

## Layout

```
engine/          Godot 4 project (384x216, integer scaling, nearest filtering)
packs/default/   original placeholder card set; makes the game run out of the box
packs/sets/      curated historical set data (dates, odds, printings by passcode)
packs/local/     (gitignored) packs built by the importer on your machine
tools/importer/  builds local packs from your own ROM dumps
tools/data/      maintainer tool for the packs/sets snapshot
tools/art/       generator for the placeholder art (CC0)
native/          GDExtension wrapping the duel rules engine
extern/          pinned submodules: ygopro-core (rules), godot-cpp, lua
docs/            pack format, roadmap
```

## Getting started

```sh
git clone --recursive <repo-url>
# or, after a plain clone:
git submodule update --init --recursive
```

Open `engine/project.godot` in Godot 4.8+ and run (F5).

Controls: arrows move, Z = A (use / confirm / talk), X = B (back), hold S =
fast forward, hold A while changing prices for bigger steps. Gamepads work too.

### What's in so far

- Walk the shop floor; everything happens at stations: shelves, the
  stockroom terminal, the register, the singles case and the play table.
- Real release calendar (2002-2006) with two pacing modes, 1st Edition
  windows, pre-orders, release-week crowds and an era-long card boom.
- Sealed product, accessories, singles with a markup, a buylist for
  customers who bring cards in, and trades for cards in your case.
- Locals, sealed nights and monthly sanctioned tournaments; whatever deck
  wins becomes the local meta and moves singles demand.
- Simulated market: prices by rarity, playability, dated banlists, edition,
  condition, hype and print status, moved by monthly national results.
- Staff (clerk, stocker) and renovations.
- Regulars generated per save, with loyalty, wishlists and decks built around mechanical
  archetypes (monster type, attribute, effect style) that open up as sets
  release.
- Deck building from the shop's own cards, legal by the banlist of the day.
- Duels on a full field (Goat-format rules): practice at the play table,
  challenge customers, or play in your own locals and sealed nights.
  Opponents play by tier, from kids who misplay to sharp competitors.
- With an imported dump, the duel screen uses that game's field, card
  frames, cursor and icons.
- Original chiptune music and sound effects, with volumes, fullscreen and
  touch controls in Options.
- Builds for Windows, Linux, web and Android (touchscreens get on-screen
  GBA buttons). See `native/README.md`.

### Using your own game data (optional)

In game: on the title screen choose **Import game data** and pick a dump you
own (or drop the file on the window). It's read on your machine and the
result is stored in the game's user folder; nothing is uploaded. This works
the same in the web build (the file stays in your browser) and on Android
(the system file picker).

From a checkout, the Python tool does the same into `packs/local/`:

```sh
python tools/importer/importer.py scan path/to/your/roms
python tools/importer/importer.py build path/to/your/roms
```

`scan` identifies supported dumps by header and hash; `build` extracts card
data and art. Packs built from dumps are never committed or distributed.

### Duels from a checkout

Release builds include everything duels need. From a checkout, build the
rules engine extension (see `native/README.md`) and fetch the card scripts
and engine data locally (they're third-party and never committed):

```sh
git clone --depth 1 https://github.com/ProjectIgnis/BabelCDB card-data
python tools/scripts/fetch_card_scripts.py
python -I tools/scripts/build_engine_data.py
```

Without them the play table shows a board preview instead.

### Tests

```sh
godot --headless --path engine -s res://tests/run_tests.gd
```

## License

AGPL-3.0-or-later (see `LICENSE`), because the bundled rules engine
([edo9300/ygopro-core](https://github.com/edo9300/ygopro-core)) is
AGPL-3.0-or-later. Submodules keep their own licenses (godot-cpp: MIT,
Lua: MIT). Original assets in `engine/assets/` are licensed as noted alongside
them.

This is an unofficial fan project. It is not affiliated with, endorsed by, or
sponsored by any trademark or copyright holder of any card game.
