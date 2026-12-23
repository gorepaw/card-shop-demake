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
deck boxes, binders, playmats). Named regulars (placeholder cast): visits,
loyalty, wishlist cards they pay over market for, talk to customers with Z,
loyal regulars always play locals. Tests in engine/tests/.
Balance pass from a 60-day autopilot sim; cozy safety net; pre-orders.
Next: story, regulars' decks once duels exist.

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
user://packs/. Next: bundle packs/default + packs/sets into exports (an
EditorExportPlugin adding them under res://packs), web file picking (JS
bridge), decide how to present the 87 printed cards neither ROM contains;
hand-fill structure deck contents.

- Map EDS layout: card table, names, stats, passcodes, art tiles/palettes
- Map WC2006 layout, merge by passcode
- `importer.py build` writes packs/local/<key>/
- Era-based boosters so the pool unlocks gradually (early sets first, 2006 cards late game)

## M3: Duels
Done: engine-agnostic GBA-style field view (`scripts/duel/duel_field.gd`):
zones, face-down/defense, piles, hands, LP/phase, cursor + inspect; a
preview at the play table lays out your own cards. It draws a plain state
dict the core wrapper will fill.

- Build the OcgDuel GDExtension (needs a C++ toolchain + SCons)
- Wrap OCG_CreateDuel / Process / GetMessage / SetResponse
- Rule preset: DUEL_MODE_GOAT (fits the EDS-WC2006 pool) or MR1
- Card scripts fetched locally (gitignored), keyed by passcode
- Message parser + prompt UI in GDScript, one prompt type at a time,
  starting with the prompts the restricted pool actually needs
- Simple rule-based AI with hand-built customer decks

## M4: Shop meets duels
- Tournament nights, customer challenges, trade-ins, a singles market
  driven by what wins
- Export pipeline: bundle packs/default next to the executable
