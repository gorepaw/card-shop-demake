# native/: OcgDuel GDExtension

Wraps [edo9300/ygopro-core](https://github.com/edo9300/ygopro-core) (pinned at
`v9.1` in `extern/ygopro-core`) as a Godot class, `OcgDuel`. The core is a
submodule, not a fork: upgrade it by moving the pin.

Status: **stub**. It exposes only `OcgDuel.get_core_version()`. The planned
API is documented in `src/ocg_duel.h`. Untested: no C++ toolchain was set up
when it was written.

## Build

Requirements: Python 3, SCons (`pip install scons`), and a C++17 compiler
(Visual Studio 2022 Build Tools on Windows, gcc/clang elsewhere).

```sh
git submodule update --init --recursive
cd native
scons platform=windows target=template_debug    # or linux / macos
```

This writes the library and `ocgcore.gdextension` into `engine/bin/`
(gitignored). Godot picks it up on the next editor start.

## Pins

| submodule | pin | license |
|---|---|---|
| extern/ygopro-core | v9.1 | AGPL-3.0-or-later |
| extern/godot-cpp | godot-4.5-stable (forward-compatible with 4.8) | MIT |
| extern/lua | v5.4.7 | MIT |

## Not in this repo

Card scripts (Lua, one per card) and card databases are fetched or built
locally by `tools/importer` and loaded through the script/card reader
callbacks at runtime. They are never committed.
