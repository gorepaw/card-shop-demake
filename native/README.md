# native/: OcgDuel GDExtension

Wraps [edo9300/ygopro-core](https://github.com/edo9300/ygopro-core) (pinned in
`extern/ygopro-core`) as a Godot class, `OcgDuel`. The core is a
submodule, not a fork: upgrade it by moving the pin.

Status: **builds and runs** (Windows, MSVC from Visual Studio 2022). The
full C API is wrapped (see `src/ocg_duel.h`): create/add cards/start,
process, messages, responses, queries, logs, and Callable-based card and
script readers. `OcgDuel.get_goat_flags()` returns `DUEL_MODE_GOAT` from the
pinned core. Exceptions are enabled for the core and Lua (script errors
unwind as C++ exceptions).

## Build

Requirements: Python 3, SCons (`pip install scons`), and a C++17 compiler
(Visual Studio 2022 Build Tools on Windows, gcc/clang elsewhere).

```sh
git submodule update --init --recursive
cd native
scons platform=windows target=template_debug    # or linux / macos
scons platform=windows target=template_release  # for exported builds
```

Exported builds need both. With the Godot 4.8 export templates installed:

```sh
godot --headless --path engine --export-release "Windows Desktop" ../build/windows/card-shop-demake.exe
```

The pack_bundler plugin adds packs/default, packs/sets, the engine data
and the pool's card scripts to the .pck (see engine/addons/pack_bundler).

### Web

Needs Emscripten **6.0.12**, the version Godot 4.8's web templates are
built with (`emsdk install 6.0.12 && emsdk activate 6.0.12`, then put
`upstream/emscripten` on PATH). The web preset uses the extension-capable
("dlink") single-threaded template.

```sh
scons platform=web target=template_release threads=no
godot --headless --path engine --export-release "Web" ../build/web/index.html
```

Godot's web build uses wasm setjmp/longjmp, so the core and Lua are built
with native wasm exceptions (`-fwasm-exceptions`); the main module supplies
the C++ exception runtime. Check a build with the `--engine-check` dev flag
(on web, dev flags go in the URL query: `index.html?--engine-check`): it
plays a quick bot duel from engine data and logs the result to the console.

### Linux

Build on Linux (or WSL) with g++ and SCons:
`scons platform=linux arch=x86_64 target=template_release` (and
`template_debug`), then export the "Linux" preset. From WSL, build in a copy
on the Linux filesystem rather than under `/mnt/c`: the long Windows paths
overflow the shell's argument limit when godot-cpp is archived, and the
build is much faster there. Copy `engine/bin/libocgcore.linux.*.so` back.
`./card-shop-demake.x86_64 --headless -- --engine-check` prints the duel
check and exits with its result.

### Android

Needs the Android SDK with NDK **28.1.13356709** (godot-cpp's default;
`sdkmanager "ndk;28.1.13356709"`), a JDK 17+ (Android Studio's bundled
`jbr` works) set as the Java SDK path in Godot's editor settings
(Export > Android), and a debug keystore. The preset builds arm64 only.

```sh
ANDROID_HOME=<sdk> scons platform=android arch=arm64 target=template_debug
ANDROID_HOME=<sdk> scons platform=android arch=arm64 target=template_release
godot --headless --path engine --export-debug "Android" ../build/android/card-shop-demake.apk
```

The debug keystore can come from the environment instead of the editor
settings (`GODOT_ANDROID_KEYSTORE_DEBUG_PATH`, `_USER`, `_PASSWORD`; Android
Studio's is `~/.android/debug.keystore`, `androiddebugkey` / `android`).
Debug builds read dev flags, one per line, from `user://dev_args.txt`:

```sh
printf -- "--engine-check\n" | adb shell "run-as io.github.gorepaw.cardshopdemake sh -c 'cat > files/dev_args.txt'"
adb logcat -s godot:I    # "Engine check: ok, ..."
```

On a touchscreen the game shows on-screen GBA buttons (`--touch` forces
them on desktop, with the mouse as a finger).

This writes the library and `ocgcore.gdextension` into `engine/bin/`
(gitignored). Then run `godot --headless --path engine --import` once (or
restart the editor) so Godot registers the extension.

## Pins

| submodule | pin | license |
|---|---|---|
| extern/ygopro-core | e7f3e9b (master, 2026-11-21; API 11.0) | AGPL-3.0-or-later |
| extern/godot-cpp | godot-4.5-stable (forward-compatible with 4.8) | MIT |
| extern/lua | 6e22fed (5.4.8, the commit the core pins) | MIT |

## Not in this repo

Card effect scripts (Lua, one per card; Project Ignis CardScripts, AGPL-3.0)
are fetched locally into the gitignored `card-scripts/` by
`python tools/scripts/fetch_card_scripts.py`, pinned to a commit tested
with the core pin above. Move both pins together. They're never committed.
The core runs scripts without unsafe libraries (no io, dofile, loadfile).
