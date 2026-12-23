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
native/          GDExtension wrapping the duel rules engine (stub)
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

Controls: arrows move, Z = A (use / confirm), X = B (back), hold S = fast
forward, hold A while changing prices for bigger steps. Gamepads work too.

### Building a local pack (optional)

```sh
python tools/importer/importer.py scan path/to/your/roms
```

```sh
python tools/importer/importer.py build path/to/your/roms
```

`scan` identifies supported dumps by header and hash; `build` extracts card
data and art into `packs/local/` (never committed).

## License

AGPL-3.0-or-later (see `LICENSE`), because the bundled rules engine
([edo9300/ygopro-core](https://github.com/edo9300/ygopro-core)) is
AGPL-3.0-or-later. Submodules keep their own licenses (godot-cpp: MIT,
Lua: MIT). Original assets in `engine/assets/` are licensed as noted alongside
them.

This is an unofficial fan project. It is not affiliated with, endorsed by, or
sponsored by any trademark or copyright holder of any card game.
