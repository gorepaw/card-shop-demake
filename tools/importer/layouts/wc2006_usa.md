# wc2006-usa layout notes (game code BY6E, 32 MiB)

All offsets are file offsets; integers are little-endian. ROM pointers are
`0x08000000 + offset`. Offsets and structures only; no game data.

## Sources

The public project https://github.com/yusjoel/yugioh-ex2006-re (a
disassembly of this ROM) was used as documentation for the passcode cipher,
description table, art format, pack tables, banlist table and UI string table.
It has **no license** (checked through the GitHub API), so it is not
AGPL-compatible to copy from: no code or data from it is in this repo. Card
names and the stats table were located independently first. Everything below
was checked against a local dump by the extractor.

## Ids

| id | meaning |
|---|---|
| card id | record index 0..2097. 0 = placeholder, 2081..2097 = tokens. Indexes names, text, stats, passcodes, art |
| database id | u16 in the stats record (4007 and up). Used by pack lists and banlists |

Alternate artworks have their own card id and share the database id. Two
cards also have a separate database id for an alternate printing; the
extractor merges records by English name and keeps the first.

## Strings

Encoding cp1252 (the Japanese column uses a custom 2-byte set, not decoded),
null-terminated, padded to even length. Each table is `u32[rows][6]` of
offsets from a pool base, columns ja, en, de, fr, it, es.

| data | pool base | offset table | rows |
|---|---|---|---|
| card names | `0x15BB594` | `0x15F3A5C` | 2098 |
| card text | `0x15FFF0C` | `0x180A508` | 2098 (the last Spanish entry overlaps the stats table) |
| UI strings | `0x1DB9C10` | `0x000F40` | 1642 |

Markup in text: `@<digit>` is a color change; `@4` plus one byte draws a list
bullet. FLIP effects have no flag and are recognised by the `FLIP:` prefix.

## Stats: `0x18169B8`, 22 bytes per card id (11 x u16)

| offset | field |
|---|---|
| +0 | database id |
| +2 | art variant (0 = main) |
| +4 | flags: 1 or 3 (meaning of 3 unknown), 0 for the placeholder |
| +6 / +8 | ATK / DEF, raw values; `0xFFFF` = "?" |
| +10 | level |
| +12 | race: 1 Dragon, 2 Zombie, 3 Fiend, 4 Pyro, 5 Sea Serpent, 6 Rock, 7 Machine, 8 Fish, 9 Dinosaur, 10 Insect, 11 Beast, 12 Beast-Warrior, 13 Plant, 14 Aqua, 15 Warrior, 16 Winged Beast, 17 Fairy, 18 Spellcaster, 19 Thunder, 20 Reptile, (21 Divine-Beast, unused), 22 spell, 23 trap |
| +14 | attribute: 1 LIGHT, 2 DARK, 3 WATER, 4 FIRE, 5 EARTH, 6 WIND, (7 DIVINE, unused), 8 spell, 9 trap |
| +16 | kind: 0 normal, 1 effect, 2 fusion, 3 fusion effect, 4 ritual, 5 ritual effect, 6 toon, 7 spirit, 8 union, 9 token, 13 spell, 14 trap |
| +18 | spell/trap type: 0 normal, 1 counter, 2 field, 3 equip, 4 continuous, 5 quick, 6 ritual |
| +20 | zero |

Records past 2097 form a second table with a different ordering; not used.

## Passcodes: `0x15B94CC`, u32 per card id

```
key   = (((card_id * 0x343FD + 0x269EC3) mod 2^32) >> 16) | 0x9EC30000
value = table[card_id] XOR key      # hex digits read as decimal
```

Non-decimal results mean no passcode (card 0 and the tokens). 2080 records
decode. Checked against five well-known passcodes.

## Art

- Index `0x15B5C00`: `u16[card_id * 2 + region]`, region 1 = non-Japanese;
  `0xFFFF` = none. The value is a picture number.
- Palette: `0x4C76C0 + picture * 128`, 64 BGR555 colors.
- Pixels: `0x510640 + picture * 4800`, 80x80 as 100 row-major 8x8 tiles,
  6 bits per pixel. Each 6 bytes are a 48-bit little-endian value holding 8
  pixels, lowest bits first. Uncompressed.
- Verified by rendering three cards.

Smaller card images exist and are not mapped.

## Booster packs: `0x1E5E2E8`, 51 x 16 bytes

`u16 price, u16 cards_per_pack, u16 card_count, u16 name_id, u16 desc_id,
u16 0, u32 list_pointer`. Pack name = UI string row `name_id - 5910`.

List entries are 4 bytes: `u16 database_id, u8 rarity, u8 0`. Rarity: 0 common,
4 secret, 5 extra alternate-art pull (skipped), 8 ultra, 0xC super, 0x10 rare.

Packs 45..50 have a null pointer (normal, effect, fusion, trap, spell, all);
the extractor builds them by filtering. Its counts are lower than the header
counts, which include alternate-art records.

A card's `rarity` comes from the first pack that lists it, else common. Each
booster also carries `card_rarities` (rarity within that set).

## Banlists: `0x1E5F6CC`, 10 x `{u32 pointer, u32 count}`

Entries: `u16 database_id, u16 copies` (0 forbidden, 1 limited, 2 semi).
Entry data starts at `0x1E5EF30`. Lists 4..9 are taken to be January 2003,
September 2003, March 2004, September 2004, March 2005 and September 2005: the
UI has those six names and only the last four contain forbidden cards. This
order is inferred, not traced in code. Lists 0..3 are unidentified. The last
four lists each name three database ids that have no card record.

## Extractor defaults (not from the ROM)

`wholesale` (60% of price), pack slot odds, `market_value` 0, and ATK/DEF 0
for "?".

## Open questions

- Pull odds per pack slot.
- Meaning of stats flags value 3.
- Names of banlists 0..3 and confirmation of the dated order.
- Pack unlock conditions, small card images, Japanese charset.
