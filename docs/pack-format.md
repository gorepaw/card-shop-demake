# Pack format

The game never reads ROMs or third-party data directly. It only reads **packs**:
folders under `packs/` that contain a `pack.json`. The default pack ships in the
repo; every other pack is built locally by `tools/importer` and is gitignored.

```
packs/<pack-id>/
  pack.json       metadata + load priority
  cards.json      card list
  boosters.json   booster products the shop can stock
  art/            optional card art (PNG, any size; drawn with nearest filtering)
```

## pack.json

```json
{
  "format": 1,
  "id": "default",
  "name": "Default Set",
  "priority": 0,
  "source": "original"
}
```

- `id`: unique, lowercase, used to namespace card ids (`default:copper_golem`).
- `priority`: higher-priority packs override lower ones when card ids collide.
- `source`: `"original"` for repo content, `"local"` for importer output.

## cards.json

```json
{
  "cards": [
    {
      "id": "copper_golem",
      "passcode": null,
      "name": "Copper Golem",
      "kind": "monster",
      "monster_types": ["normal"],
      "attribute": "earth",
      "race": "rock",
      "level": 4,
      "atk": 1500,
      "def": 1700,
      "text": "Flavor or effect text.",
      "rarity": "common",
      "art": "art/copper_golem.png",
      "market_value": 10
    }
  ]
}
```

| field | notes |
|---|---|
| `id` | pack-local string id |
| `passcode` | 8-digit card passcode, or `null`. The key that joins a card to a duel-engine script. Cards without one can be sold and collected but not dueled. |
| `kind` | `monster`, `spell`, `trap` |
| `monster_types` | any of `normal`, `effect`, `fusion`, `ritual`, `flip`, `toon`, `spirit`, `union`, `tuner`, `synchro` |
| `spell_type` / `trap_type` | `normal`, `quick`, `continuous`, `equip`, `field`, `ritual` / `normal`, `continuous`, `counter` |
| `attribute`, `race`, `level`, `atk`, `def` | monsters only |
| `rarity` | default rarity when a product doesn't say (see the rarity list below) |
| `art` | path relative to the pack folder; optional (a placeholder frame is drawn) |
| `market_value` | baseline price in cents; the market sim will move it |

## boosters.json

```json
{
  "boosters": [
    {
      "id": "starter_wave",
      "name": "Starter Wave",
      "wholesale": 60,
      "msrp": 100,
      "cards_per_pack": 5,
      "slots": [
        { "count": 4, "pool": "common" },
        { "count": 1, "weights": { "rare": 70, "super": 20, "ultra": 9, "secret": 1 } }
      ],
      "cards": ["copper_golem", "lantern_moth"]
    }
  ]
}
```

A slot pulls `count` cards either from a fixed rarity `pool` or by rolling
`weights`. `cards` is the booster's card list (pack-local ids); omit it to use
every card in the pack.

### Optional product fields

| field | notes |
|---|---|
| `printings` | `[[card id, rarity, set number], ...]`. Overrides `cards`/`card_rarities`; a card may appear with several rarities. Ids that aren't in this pack's `cards.json` are looked up as passcodes in the merged catalog (this is how `packs/sets/` works: it ships no cards). |
| `card_rarities` | `{card id: rarity}` within this set (ROM packs) |
| `release_date` | `YYYY-MM-DD`. When any product has one, only dated products are orderable, and only from that date |
| `product_type` | `booster`, `special_booster`, `starter`, `structure`, `tin`, `promo` (sets box size and shelf icon) |
| `set_code` | short code shown in menus (e.g. `LOB`) |
| `fixed` | `true` for decks: opening yields the full contents instead of rolling slots |
| `msrp`, `wholesale` | per unit, in cents |

Rarities: `common`, `short_print`, `super_short_print`, `rare`, `super`,
`parallel`, `ultra`, `gold`, `secret`, `ultimate`, `ghost`.

## Committed set data: `packs/sets/`

A curated, frozen snapshot of the real English TCG products from LOB (March
2002) to Shadow of Infinity (February 2006): set codes and names, release
dates, pack structure and odds, and printings by passcode. No card names, text
or art: those come from the player's local ROM packs and join by passcode.
Maintained with `tools/data/build_sets.py` (see `tools/data/README.md`).
