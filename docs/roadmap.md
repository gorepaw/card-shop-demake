# Roadmap

## M0: Repo skeleton (done)
- Godot 4.8 project (now 384x216), integer scaling, nearest filtering
- Pack loader + booster rolling, original default pack
- Importer `scan` (identifies dumps by header + SHA-1)
- Rules engine, godot-cpp, and Lua pinned as submodules; GDExtension stub

## M1: The shop loop (in progress)
Done: 384x216 walkable shop (tiles, furniture, collision), player with
stations (shelves, terminal, register), real-time day clock (pauses in menus),
customers who browse, queue at the register and give up if ignored, release
calendar (two pacing modes), distributor with 1st/Unlimited editions,
inventory by printing + edition + condition, opening your own packs with a
card viewer, cozy/hard difficulty, title flow, save v2, pixel font and
placeholder art. Singles market: nightly mean-reverting prices by rarity,
playability, banlist status, edition, condition and launch/out-of-print
pressure; a singles case with a markup; singles shoppers; sellers who bring
played pulls to the register for a buylist offer. Dated historical banlists
(provisional). Deck building at the play table from the shop's own cards
(40-60 main, 15 fusion, 3 copies across printings, banlist by date).
Staff (clerk rings up the line and makes buylist offers; stocker refills
shelves) with daily wages, and renovations (fifth and sixth shelves, window
sign). Dev hooks for unattended days (--speed, --auto-days) using a separate
dev save. Events at the terminal: locals (entry fee, seats, backroom prize
support) and sealed nights; release-week crowds; monthly national results
that spike the winning deck's cards (playability plus a hindsight bonus for
cards later restricted). Price guide at the terminal. Accessories (sleeves,
deck boxes, binders, playmats). Regulars: visits,
loyalty, wishlist cards they pay over market for, talk to customers with Z,
loyal regulars always play locals. Tests in engine/tests/.
Balance pass from a 60-day autopilot sim; cozy safety net; pre-orders.
Regulars' decks arrived with M3 (archetypes).

- Single-screen shop: shelves, counter, stockroom
- Buy boosters wholesale, stock shelves, set prices
- Customers walk in, browse, buy, open packs at the counter
- Day/night cycle, cash ledger, save/load
- Pixel font + original tileset (replace Godot's default font)

## M2: Local packs from user dumps (mostly done)
Done: WC2006 + EDS extractors, `importer.py build`, catalog merge by passcode
(2,189 cards), committed real-set snapshot (44 products, 3,408 printings).
In-game importer (GDScript port, output identical to the Python tool):
title screen "Import game data" or drop a dump on the window; packs go to
user://packs/. Exports bundle packs/default + packs/sets (an
EditorExportPlugin adds them under res://packs). On web the browser's own
file picker hands the dump over through the JavaScript bridge; imports
persist in IndexedDB (both dumps tested in headless Chrome: 2,201 cards,
duels with the dump's art). Structure decks open as their real lists.
Printings neither ROM contains are cut by design.

- Map EDS layout: card table, names, stats, passcodes, art tiles/palettes
- Map WC2006 layout, merge by passcode
- `importer.py build` writes packs/local/<key>/
- Era-based boosters so the pool unlocks gradually (early sets first, 2006 cards late game)

## M3: Duels
Done:
- Engine-agnostic GBA-style field view (`scripts/duel/duel_field.gd`):
  zones, face-down/defense, piles, hands, LP/phase, cursor + inspect; a
  preview at the play table lays out your own cards.
- OcgDuel GDExtension over ygopro-core (v11, Lua 5.4.8), built with MSVC;
  Goat duels run real card scripts to the first prompt.
- Card scripts and engine card data built locally, bundled into exports.
- Opponent decks (`scripts/duel/deck_builder.gd`): legal 40-card decks from
  cards released by the in-game date, styled by tier; regulars' decks
  change monthly.
- Duel UI graphics from the player's EDS dump: both importers extract the
  field, card backs and frames, cursor, digits, phase letters and icons into
  the local pack's ui/; the field view switches to the EDS layout when they
  are present (`scripts/duel/duel_skin.gd`), drawn look otherwise. A face-up
  field spell shows its own terrain; attacks show sword and shield markers;
  a wait sign shows during the rival's turn.
- Protocol layer (`ocg*.gd`): every message and prompt decoded, every
  response built, board snapshots with hidden information masked; soaked
  over hundreds of random duels with no rejected answers.
- Live duels (`duel_session.gd`, `duel_prompts.gd`, `duel_screen.gd`): A on
  a card lists its commands, Start/B opens the phase menu, other prompts are
  menus; effect and system strings come from local engine data.
- Opponents (`simple_agent.gd`): rule-based play, difficulty by tier (kids
  play randomly, rivals never blunder).
- Practice duels at the play table; challenge any customer by talking to
  them (once per person per day; regulars use their monthly deck, gain
  loyalty; a win is worth a little reputation).
- Targets picked on the field: the choices blink, A picks, Start confirms.
- Play in your own locals: at closing, three rounds against tonight's
  players (loyal regulars bring their decks); the record shows in the
  night's summary and wins add reputation. Sealed nights too: you open six
  of the event's packs (the pulls are yours) and play a deck built from
  them against decks from the same product.

- Deck archetypes (engine/scripts/duel/archetypes.gd), defined only by
  mechanics: monster type, attribute, card type and effect-category bits
  from engine data. An archetype opens once 12 playable matching cards are
  out. Regulars each like a few and play the first one open, so their
  decks change as sets release; competitive regulars wish for their
  archetype's best cards. Crowd challengers and locals players get a
  random open archetype.
- Duel menus use the dump's command icons and their label graphics
  (summon, set, flip, positions, attack, activate, view, surrender) and its
  YES/NO graphics; plain text when no UI has been imported.

## M4: Shop meets duels
Done so far:
- A singles market driven by what wins: each locals night crowns an
  archetype (loyal regulars' decks plus crowd decks, odds by skill and
  deck strength). It becomes the local meta: singles shoppers want its
  cards 2.5x as much, its best cards' prices rise, about a third of
  crowd duelists copy it, and customers mention it. Monthly nationals
  name a winning archetype too, and half the time the local scene copies it.
  Taking first yourself means no archetype wins that night.
- Sanctioned tournaments at the terminal: once a month with the
  tournament tables and reputation 65+. $15 fee, a $60 sanctioning cost,
  a prize pack per 2 players, a sharper field (60% competitive), bigger
  reputation and loyalty swings, a stronger push on the winner's prices.
  You can play in them too (4 rounds).
- Trades: some customers who bring cards in want a card from your case
  instead (worth $2+). They offer cards from their binder plus cash for up
  to half, worth 0.8-1.3x the card. Take it, look first, or pass; the
  clerk takes even-or-better deals. Dev flag --trade.
- Release nights: in a set's release week, with 6+ of its packs in the
  backroom, host a launch at close. Players (1.6x the usual interest) buy
  3 packs each at MSRP and open them there; the set's chase cards get
  hyped and reputation rises.
- Staff skill: clerks and stockers level up at 10 and 30 days on the
  job (faster ring-up; more frequent, fuller restocks) and their wage
  rises 25% per level. Letting someone go loses it.
- Ante for customer duels: before the duel you see a random card from
  each deck (and can look at them or back out); the winner takes both.
  Losing takes yours out of your deck; winning puts theirs in the case.
- Procedural regulars: each save generates its own (original names, look,
  tier, three favourite archetypes), starting with four. Reputation makes
  room for up to ten, and ones whose loyalty bottoms out stop coming; the
  day summary says who's new and who left. Old saves get a fresh set.
- Banlists from a curated snapshot: the eight official TCG lists from
  2003-01 to 2006-09 in packs/sets/banlists.json (passcode + limit +
  date, built by tools/data/build_banlists.py). Dump lists are ignored, and
  banlists now work without a ROM.
- Structure decks open as their real 40-card lists: copy counts per set
  number from the decks' public set lists, in the snapshot as `copies`.
- Release builds: Windows and web exports with the duel engine. The web
  build runs real duels (Emscripten 6.0.12, wasm exceptions, Godot's
  extension-capable template); `--engine-check` proves a build plays a
  duel, and web builds take dev flags from the URL query.
- Linux build: x86_64 export with the duel engine (built in WSL); the
  export's headless `--engine-check` passes.
- Playtest tools: F9 bug reports (screenshot, save, where you were, recent
  errors, into user://bug_reports; tools/dev/reports.py reads them), F10
  debug panel (cash, reputation, speed, skip days, spawn customers, free
  stock, practice/win/lose duels, save slots, error log), How to play,
  build stamp in exports. Demo: docs/playtest.md.
- Android build: arm64 APK with the duel engine (NDK 28.1), landscape,
  immersive. Touchscreens get on-screen GBA buttons (d-pad, A/B, L/R,
  Start/Select; multi-touch, slide between directions) and hints name
  them instead of keys. Verified on an emulator: `--engine-check` plays
  its duel, and "Import game data" opens the system file picker and
  imports a dump; debug builds take dev flags from user://dev_args.txt.
- Audio: an original chiptune set from tools/art/gen_audio.py (shop and
  duel loops, win/lose/day-end jingles, menu, register, door, pack, card
  and duel effects; 8-bit 22 kHz WAVs with loop points). The `Audio`
  autoload plays it; same-named files in packs/local/audio/ override it.
  `--mute` silences dev runs; `--auto-days` mutes.
- Options menu (title and terminal): music and effect volumes,
  fullscreen (desktop), touch buttons auto/on/off. Saved to
  user://settings.cfg; dev runs use user://dev_settings.cfg and stay
  windowed.
- Export pipeline: bundle packs/default next to the executable

## Later
- Research: the ROMs' sound driver (Konami's in-house "GUN" driver, no
  public documentation). Map its song table, sequence format and samples,
  then extract music and effects locally into packs/local/audio/ like the
  rest of the importer's output (never committed). Decided 2026-12-23.
