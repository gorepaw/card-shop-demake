# The Eternal Duelist Soul (USA), AY5E

File offsets (ROM address minus 0x08000000). Offsets and structures only; no
dumped data. Verified on SHA-1 510fbba212aca9bab95ea12f8fd933e62ee34dea.

## Card tables

All are indexed by internal id 0..820 (0 = placeholder). Ids are in
alphabetical name order, and alternate artworks are separate records.

| offset | element | content |
|---|---|---|
| 0x22C720 | char[64] | English name, NUL padded |
| 0x239460 | char[64] | blank block (unused here) |
| 0x2461A0 | char[480] | card text, NUL padded (ends at 0x2A6500) |
| 0x2A6500 | 4320 bytes | art (ends at 0x608360) |
| 0x608360 | u16[64] | art palette, BGR555 |
| 0x621DE0 | u32 | packed stats |
| 0x622AB4 | u16 | card number (collection number minus 1; 2000+ for alternate art) |
| 0x623120 | 4 bytes | password, big-endian BCD; FF FF FF FF if none |
| 0x623DF4 | u16 | reverse map: card number order -> internal id (not used) |

## Stats word

| bits | field |
|---|---|
| 0-8 | DEF / 10 |
| 9-17 | ATK / 10 |
| 18-19 | subtype |
| 20-24 | race / card kind |
| 25-28 | level |
| 29-31 | attribute |

Attribute: 0 none (spell/trap), 1 light, 2 dark, 3 water, 4 fire, 5 earth,
6 wind.

Race: 1 dragon, 2 zombie, 3 fiend, 4 pyro, 5 sea serpent, 6 rock, 7 machine,
8 fish, 9 dinosaur, 10 insect, 11 beast, 12 beast-warrior, 13 plant, 14 aqua,
15 warrior, 16 winged beast, 17 fairy, 18 spellcaster, 19 thunder, 20 reptile,
21 trap, 22 spell, 23 non-card entry (skipped), 24 god card (exported as
divine / divine_beast; the stored attribute is ignored).

Monster subtype: 0 normal, 1 effect, 2 fusion, 3 ritual. No separate toon or
flip bit is known; the extractor derives them from the name ("Toon") and the
text prefix ("FLIP").

Spells and traps have no ATK; bit 17 (top ATK bit) acts as a flag:

| kind | subtype | flag 0 | flag 1 |
|---|---|---|---|
| spell | 0 | normal | |
| spell | 1 | field | equip |
| spell | 2 | continuous | quick-play |
| spell | 3 | ritual | |
| trap | 0 | normal | counter |
| trap | 1 | | normal (traps that become equips) |
| trap | 2 | continuous | |

## Art

72x80 pixels, 9x10 tiles of 8x8, row-major. 6 bits per pixel, packed
little-endian (4 pixels in 3 bytes; 48 bytes per tile). Uncompressed. Record
index = internal id.

## Booster packs

Pack table at 0x1A562C: 28 x {u32 pointer to tier block, u32 pack number}.
Pack numbers: 1-7, 11, 12, 21-23, 33, 41, 501-509, 801, 802, 901-903.

Tier block: 8 x {u32 pointer, u32 count}; null pointer = empty tier. Each list
is u16 card numbers (not internal ids). Together the lists cover 816 records.

Rarity by tier index is inferred from list sizes and contents: 7 common,
6 rare, 5 super, 4 ultra, 0-3 secret.

## Duel UI

No compression: a scan finds no usable LZ77 streams outside the card tables.
Everything below is raw 4bpp tiles plus 16-color BGR555 palettes (color 0 =
transparent; the stored color 0 is a green marker). The duel screen setup is
the function at 0x609C4; it calls 0x6041C (BG control + terrain), 0x6075C (BG
tiles and palettes), 0x60578 (OBJ tiles and palettes) and draws the field
sheet. The loaders copy with memcpy helpers at 0x752B0 (dst, src, len) and
0x75294 (16-bit), so (VRAM dst, ROM src, len) triples can be read straight off
their literal pools.

### Duel video layout

| BG | BGCNT | content |
|---|---|---|
| BG0 | prio 3, char 0x06004000, screen 0 | terrain, 4x4 tiles repeated over 32x32 |
| BG1 | prio 2, char 0x06004000, screen 1, 256x512 | field overlay sheet (palette bank 6, tiles from 0x10) |
| BG2 | prio 1, char 0x06004000, screen 3, 256x512 | LP digits, phase letters |
| BG3 | prio 0, char 0x06004000, screen 5 | (not mapped) |

Map buffers in IWRAM are 0x0300045C + 0x800 * screen block.

### Tile sheet format

Used for the field, terrains and the icon sets. All counts are u16 stored four
times (only the first is read):

    u16 colors x4, u16 palette[colors]
    u16 tiles  x4, tiles[tiles] (32 bytes each)
    u16 cells  x4, {u16 pos, u16 tile}[cells]

`pos` = x | y << 8 (in tiles). `tile` = sheet tile index; the loader adds a
VRAM base and ORs in a palette bank (bits 10/11 would be flips; none are set in
the assets used here). Loaders: 0x731D0 (palette bank, tile base, sheet, into
BG1's buffer) and 0x7326C (same, generic). Sheets are padded to 2-byte
alignment, so the next sheet can start 2 bytes after the previous ends.

### Assets

| offset | format | content | exported as |
|---|---|---|---|
| 0x67793C | 16 colors | OBJ palette 0 / BG palette 1 | |
| 0x67795C | 16 colors | OBJ palette 1 / BG palette 2 (frames) | |
| 0x67797C | 4 x 32x32 OBJ cells (16 tiles each, 1D) | glove cursor: point, grab, open, magnifier | cursor, cursor_grab, cursor_open, cursor_view |
| 0x67817C | same | card back: upright, two flip steps, sideways | card_back (cell 0), card_back_def (cell 3) |
| 0x67897C | same | card frame, normal (yellow) | frame_normal, frame_normal_def |
| 0x67917C | same | effect (orange) | frame_effect(_def) |
| 0x67997C | same | fusion (purple) | frame_fusion(_def) |
| 0x67A17C | same | ritual (blue) | frame_ritual(_def) |
| 0x67A97C | same | trap (pink) | frame_trap(_def) |
| 0x67B17C | same | spell (green) | frame_spell(_def) |
| 0x67B97C | 4x4 BG tiles, row-major, palette 0x67793C | deck pile (stacked backs) | deck_pile |
| 0x67BB7C | sheet, 73 tiles, 462 cells, ends 0x67CC0C | field overlay | field_overlay, field, zone_*, lp_box_* |
| 0x086550 | u32[15] | terrain sheet per field type (10 unique, 4x4 tiles each, 0x278 bytes) | terrain_0..terrain_14 |
| 0x67E4BC | 16 colors | digit palette (BG bank 3) | |
| 0x67E6BC | 6 sets x 10 tiles | digits 0-9, 8x8. Set 0: black on transparent (LP). Sets 1-5: black, green, blue, red, grey on white | digits, digits_1..digits_5 |
| 0x67EE3C | 16 colors | HUD palette (BG bank 4) | |
| 0x67EE5C | 2 tiles | "LP" label | lp_label |
| 0x67EE9C | 12 tiles | phase letters D S M1 B M2 E, highlighted then normal | phase_*, phase_*_off |
| 0x68147C / 0x68149C | palette / 9 tiles | BG bank 8 misc (not exported) | |
| 0x684EFC | 16 BG tiles (4 used, 2x2 row-major), BG palette 1 | X-over-hourglass mark drawn on empty zones that are locked (code at 0x60F38, check at 0x8940) | zone_locked |
| 0x63840C / 0x63842C | palette / 16 tiles | small font: 0-9 (glyph in columns 1-3, drawn 4 px apart), ATK (2 tiles), DEF (2 tiles), ?, x | digits_small (4 px glyphs), label_atk, label_def |
| 0x198950 | u32 ptr | icon palettes: [attr] for attributes 1-6, then 0, spell 0x198970, trap 0x198974, divine 0x198978 | |
| 0x19897C | u32 ptr | 16x16 OBJ icon tiles (2x2, 1D), same slots | icon_attr_*, icon_spell, icon_trap, icon_attr_divine |
| 0x1989AC | u32 ptr[9] | sheet versions of the 9 icons above, own palettes (not exported) | |
| 0x1989D4 | u32 ptr[6] | 16x16 sheets: counter, field, equip, continuous, quick-play, ritual | icon_<type> |
| 0x637394 / 0x637454 | 6 tiles / palette | 8x8 duel versions of the same, same order | icon_<type>_small |
| 0x1989F0 | u32 ptr[20] | 16x16 race icon sheets, race order 1-20 | icon_race_<race> |
| 0x67FC3C / 0x67FC5C | palette / 16 x 16x16 OBJ cells (2x2 tiles) | duel command icons, 13 used, command order below | cmd_<command> |
| 0x68045C / 0x68047C | palette / 16 x 32x16 OBJ cells (4x2 tiles) | command name labels, same order | cmd_<command>_label |
| 0x68467C / 0x68487C | palette / 3 sets x 3 frames of 16x16 (12 tiles per set) | battle markers: sword, shield, shield with an X emblem; frames turn the marker edge-on | marker_sword, marker_shield, marker_shield_x (+ _1, _2) |
| 0x68167C / 0x68187C | palette / 10 x 16x16 | A button (5 frames), then B button (5 frames) | prompt_a, prompt_b (+ _1.._4) |
| 0x681D7C | 8 tiles, palette 0x68167C | small arrow and card icons (not exported) | |
| 0x681E7C | 2 x 32x16 (4x2 tiles), palette 0x68167C | YES, NO | prompt_yes, prompt_no |
| 0x68557C / 0x68559C | palette / 2 x 64x32 (8x4 tiles) | "Wait..." indicator, 2 frames | wait, wait_1 |

OBJ cells use 1D mapping, which is row-major within a cell, so all of the
above read as row-major tiles. Animation frames are exported as `<name>`,
`<name>_1`, ...

The OBJ loader (0x60578) puts palettes in OBJ slots 0 (0x67793C), 1
(0x67795C), 2 (command icons), 3 (labels), 4 (prompts), 5 (markers), 6
(wait), and tiles at OBJ tile 0x000 (cursor), 0x040 (card back), 0x080-0x1C0
(frames), 0x200/0x20C/0x218 (marker sets), 0x224 (command icons), 0x264
(labels), 0x2E4 (A/B), 0x30C (YES/NO, from 0x681E7C), 0x31C (0x681D7C),
0x324 (wait). The command menu (0x1D850 icons, 0x1D960 labels) walks a
13-bit command mask; icon tile = 0x224 + 4 * bit, label = 0x264 + 8 * bit.
Command order: view, def_pos, atk_pos, flip, set, summon, activate, attack,
draw, surrender, fusion, sp_summon, sp_summon_def (the last two share a
label; the icons show attack and defense position). Marker sets are drawn
by 0x6120C with tile base 0x20C or 0x218 chosen per linked-card type
(jump table at 0x613A0).

Icon selection (code at 0x5AE8): race 21 uses the trap icon, 22 spell, 24
divine; monsters use the attribute slot. Spell/trap type icon index = (stats
bits 17-19) - 1, i.e. subtype * 2 + flag - 1, matching the table in "Stats
word" (0 counter, 1 field, 2 equip, 3 continuous, 4 quick-play, 5 ritual).
Frame selection (0x1A238): race 22 -> spell frame, 21 -> trap frame, monsters
by subtype.

### Field composition

The field sheet uses map columns 0-29 and rows 9-30 of BG1 (240x176 px; the
duel scrolls BG1 vertically). Index-0 pixels and empty cells show BG0, which
repeats the 32x32 terrain from the terrain table (entry 0 = default field;
entry chosen by the low nibble of duel state byte 0x020192E0 + 0x1ACC; see
"Field terrain selection").
`field` = overlay over terrain_0; `field_overlay` keeps the transparency.
Layout in map tiles: zones are 4x4 at columns 5, 9, 13, 17, 21; opponent spell
row 10, opponent monster row 14, LP boxes rows 18-21 (player columns 4-12,
opponent 17-25), player monster row 22, player spell row 26 (sharing a
border with the monster row). Columns 0-3 and 26-29 hold five pile slots
each. zone_spell and zone_monster are crops of the opponent's zones; they
look the same. LP digits go into BG2 at 5 digits, tile = 0x244 + set * 10 +
digit (code at 0x608BC); phase letters at BG2 index 0x286 (player) and 0x273
(opponent), highlighted tile = normal - 6 (0x60964).

### Field terrain selection

Duel actions are queued as 8-byte records {u16 opcode | 0x8000 for the
second player, u16 arg1, u16 arg2, u16 arg3} by 0x1EC58 (r0-r3) into a list
at 0x020185C0 + 8 (count at +0x808). The runner (0x1ECA8) copies one into
0x020185C0 and dispatches on opcode & 0xFFF through a 229-entry jump table at
0x1ECEC. Opcode 0x11 (handler 0x16488) calls the terrain loader 0x6044C with
arg1 and stores arg1 & 0xF into the low nibble of 0x020192E0 + 0x1ACC, which
the duel screen setup (0x60A16) reads back.

Pushers of opcode 0x11:
- 0x30F84, the field spell activation handler: card id = u16 at the effect
  context & 0x7FF, card number from the card number table, terrain index =
  0x8300(card number), push(0x11, terrain, 1, 0).
- 0x1F942: duel start, arg1 = low nibble of 0x03000040 + 0x488A (the duel's
  default terrain, set outside the card data).
- 0x17542, 0x18AAE, 0x18BAA, 0x18CDA: arg1 = 0 (back to the default field
  when the field card leaves).

0x8300 is a compiled switch over card numbers (a compare tree, no data
table): 14 cases returning 1-14, default 0. The importer runs it with a
tiny Thumb interpreter (`_thumb_call`: shifts, add/sub/mov/cmp, PC-relative
loads, branches, bx lr) for every record's card number and writes the
non-zero results to `ui/ui.json` as `"terrain_for": {passcode: index}`. In
this dump 13 records with a passcode hit a case (13 distinct indices, which
use 8 distinct terrain sheets, none of them the default); one case matches
no card record.

The card effect table holds 24-byte records {u32 card number, u32
activation handler, 4 more u32} in card number order (as far as checked);
the 14 records whose handler is 0x08030F85 are the field spell cases (first
at 0x19AE6C). It is not needed for the terrain map.

## Verification

- Stats: Blue-Eyes White Dragon, Dark Magician, Celtic Guardian match known
  ATK/DEF/level/attribute/race.
- Passwords: the table offset is referenced by the password search code
  (literal at 0x7C35C, 820 entries); anchor cards match known passcodes.
- Art: rendered several cards and checked visually.
- Duel UI: every exported asset rendered and checked visually; command
  icons line up with their labels.
- Terrain map: the 13 cards it covers are exactly the records whose stats
  say field spell.
- Packs: every listed card number resolves through the card number table.

## Open questions

- About 60 records have no password (rituals, fusions, promos, god cards).
  They are exported with `passcode: null` and id `eds-<card number>`; join by
  name with another source to give them a duel script.
- Pack names, unlock conditions, prices and pull odds are not mapped.
- Exact meaning of tiers 0-3.
