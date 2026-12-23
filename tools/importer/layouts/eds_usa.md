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

## Verification

- Stats: Blue-Eyes White Dragon, Dark Magician, Celtic Guardian match known
  ATK/DEF/level/attribute/race.
- Passwords: the table offset is referenced by the password search code
  (literal at 0x7C35C, 820 entries); anchor cards match known passcodes.
- Art: rendered several cards and checked visually.
- Packs: every listed card number resolves through the card number table.

## Open questions

- About 60 records have no password (rituals, fusions, promos, god cards).
  They are exported with `passcode: null` and id `eds-<card number>`; join by
  name with another source to give them a duel script.
- Pack names, unlock conditions, prices and pull odds are not mapped.
- Exact meaning of tiers 0-3.
