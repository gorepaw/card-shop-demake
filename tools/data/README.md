# Set snapshot builder (maintainers only)

`packs/sets/` is a curated, frozen snapshot of the English TCG retail products
from 2002-03-08 to 2006-02-18, committed to the repo. Players never rebuild it:
the upstream database changes too much for that to be reliable.

```
python tools/data/build_sets.py            # diff against the snapshot, write nothing
python tools/data/build_sets.py --write    # overwrite after reviewing the diff
python tools/data/build_sets.py --refresh  # refetch (otherwise uses the cache)
```

The snapshot holds passcodes, rarities, set numbers and product facts only.
No card names, text or art. Never commit the cache (`packs/local/.cache/`).

## Source and terms

Data from the [YGOPRODeck API](https://ygoprodeck.com/api-guide/)
(`cardsets.php`, `cardinfo.php`). Checked 2026-12-23: the API guide states no
redistribution licence and no attribution requirement. It asks users to "download
and store all data pulled from this API locally", limits requests to 20 per
second, and forbids hotlinking images (none are downloaded here). We credit
YGOPRODeck as a courtesy. This project is not affiliated with or endorsed by
YGOPRODeck or any rights holder.

## Selection

The list is explicit in `SELECTION`: 18 core boosters, 4 reprint boosters,
2 duelist packs, 6 starter decks, 6 structure decks, 4 tin releases and
4 special editions.

Left out: tournament packs, league and hobby league cards, magazine, video game,
movie, toy and event promos, sneak peek and prize cards, the Master Collection
and Forbidden Legacy box sets, the structure deck deluxe bonus cards, and Spell
Ruler (the later rename of Magic Ruler).

## Rules

- Numbering: North American (`LOB-001`) first, else `-EN`. Other regions only
  fill holes in that numbering.
- Malformed duplicate set numbers are dropped.
- A card listed as both common and (super) short print keeps the short print.
- A card can have several printings in one set (for example ultra and ultimate).
- Upstream keys some cards by an alternate-art id one above the printed
  passcode; the printed passcode is stored.

| Upstream rarity | Snapshot |
|---|---|
| Common, Rare | `common`, `rare` |
| Super Rare, Ultra Rare | `super`, `ultra` |
| Secret Rare, Prismatic Secret Rare | `secret` |
| Ultimate Rare | `ultimate` |
| Ghost Rare, Gold Rare | `ghost`, `gold` |
| Short Print, Super Short Print | `short_print`, `super_short_print` |
| Normal / Super / Ultra Parallel Rare | `parallel` |

## Odds, sizes and prices

None of these are official. Treat them as tunable estimates.

- Core packs: 9 cards, 8 from the common pool and 1 rare or better. Per pack:
  super 1/5, ultra 1/12, secret 1/31, ultimate 1/24, otherwise rare.
  Community figures disagree (super 1/4 to 1/5, secret 1/23 to 1/31):
  [Yugipedia](https://yugipedia.com/wiki/Core_Booster),
  [Fandom](https://yugioh.fandom.com/wiki/Booster_Pack), both read only as
  search summaries. The ultimate rate has no good source.
- Common pool weights per card: common 1, short print 0.75, super short print
  0.4 (guess).
- Dark Beginning / Revelation: 12 cards. Duelist Packs: 5 cards. Both reuse the
  foil odds above (guess).
- Structure decks: 40 cards. Starter decks: 50.
- Tins: 1 promo plus 5 booster packs. Only the 2005 packs are sourced
  ([Yugipedia](https://yugipedia.com/wiki/Collectible_Tins_2005)); earlier tins
  are guesses.
- Special editions: 1 promo plus 3 packs of the parent set (guess).
- MSRP in US cents: core 399, reprint 499, duelist 299, starter 999, structure
  1099, tin 1999, special edition 1299. Wholesale is 60% of MSRP.

## Known gaps

- Structure decks: the card database has no copy counts, so `copies`
  (passcode -> count, for cards with more than one) comes from each deck's
  [Yugipedia](https://yugipedia.com/) set card list (TCG-EN), matched by set
  number; only numbers and quantities are read (cached in
  `packs/local/.cache/yugipedia/`). A deck whose counts don't add up to 40
  keeps `contents_complete: false`.
- `num_of_cards` upstream counts regional variants and extra rarities, so it
  differs from the distinct card count for many sets. The script prints these.
- Dark Beginning 2 has six holes in its numbering.
- Soul of the Duelist short prints are as upstream lists them (unverified).

## Banlists

`build_banlists.py` writes `packs/sets/banlists.json`: each official TCG
Forbidden & Limited list from 2003-01 to 2006-09 as an effective date plus
passcode -> copies allowed, for cards in the set snapshot. No card names.

```
python tools/data/build_banlists.py            # diff, write nothing
python tools/data/build_banlists.py --write
```

Sources: the lists from [YAML Yugi's limit regulation data](https://github.com/DawnbrandBots/yaml-yugi-limit-regulation)
(Konami's TCG lists by Konami card id; its code is AGPL-3.0), and Konami id ->
passcode from the YGOPRODeck API (`cardinfo.php?misc=yes`). Both cached in
`packs/local/.cache/`, never committed. Dates are the European site's
effective dates, as that dataset records them. The game ignores lists found
in imported dumps.
