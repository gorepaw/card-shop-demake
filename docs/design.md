# Design

Decisions from the 2026-12-23 design interview. This is the source of truth
for scope; update it when a decision changes.

## Pillars

1. **Run the shop.** A walkable top-down card shop in the early-2000s card boom.
2. **Duel.** Co-equal with the shop: duel customers, host and play events,
   build decks out of your own inventory.
3. **Collect and trade.** A living singles market where printings, edition and
   condition matter and prices follow the meta.

## Decisions

| Area | Decision |
|---|---|
| Structure | Shop sandbox through the era, then free play continues. No story campaign for now (maintainer decision 2026-12-23) |
| Tone | Nostalgic early 2000s: playground hype, price spikes, counterfeit scares; the era itself is the story |
| Protagonist | Original shopkeeper; the player picks the name and look. Franchise characters stay out of the repo |
| World | Shop only (floor, backroom, play area); grows through renovation |
| Player | Walks around top-down; management happens at stations (register, stockroom terminal, singles case) |
| Calendar | Sets release in real TCG order, LOB (Mar 2002) to Shadow of Infinity (Feb 2006); sets go out of print over time |
| Pacing | Chosen at new game: 1 in-game week = 1 real month (about 48 weeks), or real calendar days (about 1,400 days) |
| Day clock | Real time while walking and working; pauses in menus and duels |
| Products | Sealed boosters, boxes, starter/structure decks and tins; singles; customer trade-ins and buylist; accessories |
| Printings | Each copy = printing (set + rarity) + edition (1st/Unlimited) + condition grade |
| Market | Simulated: prices move with tournament results (local and "national"), banlists, scarcity and print status; consultable price guide |
| Customers | Procedural regulars per save (original names, tier, favourite deck archetypes; more as reputation grows), plus a procedural crowd. No story cast |
| Duel rules | Fixed Goat-format rules (DUEL_MODE_GOAT); banlist follows the in-game date (historical lists) |
| Player cards | Shop stock is your stock: open your own packs or pull singles into your deck, at the cost of sales |
| Duel view | Full field, GBA style: zones, card icons, art on inspect, full chain/prompt UI |
| Duel AI | Tiered by duelist: kids misplay, competitive regulars play well, rivals are strongest |
| Growth | Expand and renovate, hire staff (wages, skills), host events (locals, sealed nights, sanctioned events, release days) |
| Failure | Chosen at new game: cozy (no game over) or hard (bankruptcy ends the run) |
| Online | None; fully single-player |
| Duel stakes | Ante: each duelist puts up a random card from their deck, the winner takes both (decided 2026-12-23) |
| Banlists | A curated frozen snapshot of the real TCG lists (passcode + limit + date), like the set data; not read from the dump |
| Archetypes | Decks are built around archetypes defined only by mechanics (monster type, attribute, card type, effect category such as burn or stall), never by card or archetype names. An archetype opens up once enough matching cards are out by the in-game date |
| Platforms | Windows, Linux, macOS, web, Android |
| Resolution | 384x216 base (16:9), integer scaling where possible; sized around 80x80 / 72x80 card art |
| Importer | Ported into the game (GDScript): the player picks their ROM file on first run; it is read locally and never uploaded. The Python importer stays as a dev and reference tool |
| Assets | Claude-made placeholder pixel art for now. Audio: the ROM's music and sound effects extracted locally by the importer, with credited CC0 packs as the fallback |
| Set data | Real set lists, dates and rarities are committed as a curated frozen snapshot (`packs/sets/`); the ROMs' simplified in-game rarities are not used for products |
| Missing cards | Printings neither ROM contains (87 in the snapshot) are cut: they never appear in packs, the price guide or the market (decided 2026-12-23) |
| Card scripts | Project Ignis CardScripts + engine data from BabelCDB: kept out of the repo, bundled in release builds for the card pool; Goat-format variants preferred where they exist (decided 2026-12-23) |

## Technical consequences

- Catalog: canonical cards keyed by passcode (else name), printings per set,
  and per-copy edition/condition in inventory (implemented in `packs.gd`).
- Calendar service: in-game date drives set availability, banlist and events.
- Market service: per-printing price state, updated nightly from simulated demand.
- Inventory is shared between shop stock and the player's decks.
- The duel engine must build for web (wasm) and Android, not just desktop.
- The in-game importer needs the same extraction logic as `tools/importer/layouts/`.

## Open questions

- Structure deck contents need hand-filling (no copy counts in the source).
