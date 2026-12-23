"""Yu-Gi-Oh! Ultimate Masters: WCT 2006 (USA), game code BY6E.

Extracts English card data, art, booster definitions and banlists from the
user's own dump. Offsets and encodings are documented in wc2006_usa.md.
"""
from __future__ import annotations

import re
import struct

import gba

KEY = "wc2006-usa"

N_RECORDS = 2098  # record 0 is a placeholder, the last 17 are tokens
LANG_EN = 1       # column order: ja, en, de, fr, it, es

NAME_POOL = 0x15BB594
NAME_OFFSETS = 0x15F3A5C   # u32[N_RECORDS][6]
TEXT_POOL = 0x15FFF0C
TEXT_OFFSETS = 0x180A508   # u32[N_RECORDS][6]
STATS = 0x18169B8          # 22-byte records
PASSCODES = 0x15B94CC      # u32[N_RECORDS], obfuscated
ART_INDEX = 0x15B5C00      # u16[card_id * 2 + region]
ART_PALETTES = 0x4C76C0    # 64 BGR555 colors per picture
ART_TILES = 0x510640       # 80x80, 6 bits per pixel
ART_SIZE = 80
ART_BYTES = ART_SIZE * ART_SIZE * 6 // 8
UI_OFFSETS = 0xF40         # u32[1642][6]
UI_POOL = 0x1DB9C10
UI_ROWS = 1642
PACK_TABLE = 0x1E5E2E8     # 51 x 16 bytes
PACK_COUNT = 51
PACK_STRING_DELTA = -5910  # pack name id -> UI string row
BANLIST_TABLE = 0x1E5F6CC  # 10 x {u32 pointer, u32 count}

ATTRIBUTES = {1: "light", 2: "dark", 3: "water", 4: "fire", 5: "earth", 6: "wind", 7: "divine"}
RACES = dict(enumerate((
    "dragon", "zombie", "fiend", "pyro", "sea_serpent", "rock", "machine", "fish",
    "dinosaur", "insect", "beast", "beast_warrior", "plant", "aqua", "warrior",
    "winged_beast", "fairy", "spellcaster", "thunder", "reptile", "divine_beast"), 1))
KIND_MONSTER = {
    0: ["normal"], 1: ["effect"], 2: ["fusion"], 3: ["fusion", "effect"], 4: ["ritual"],
    5: ["ritual", "effect"], 6: ["toon", "effect"], 7: ["spirit", "effect"], 8: ["union", "effect"],
}
KIND_TOKEN, KIND_SPELL, KIND_TRAP = 9, 13, 14
SPELL_TYPES = {0: "normal", 2: "field", 3: "equip", 4: "continuous", 5: "quick", 6: "ritual"}
TRAP_TYPES = {0: "normal", 1: "counter", 4: "continuous"}
RARITIES = {0x00: "common", 0x04: "secret", 0x08: "ultra", 0x0C: "super", 0x10: "rare"}
UNKNOWN_STAT = 0xFFFF      # printed as "?"
# Position in the game's banlist table. 4..9 follow the six dated list names in
# the UI strings; 0..3 are unidentified lists without forbidden cards.
BANLIST_IDS = ("unnamed_0", "unnamed_1", "unnamed_2", "unnamed_3", "2003_01", "2003_09",
               "2004_03", "2004_09", "2005_03", "2005_09")
# The last six packs have no card list; the game filters the whole pool.
CATEGORY_PACKS = {
    45: lambda c: c.get("monster_types") == ["normal"],
    46: lambda c: "effect" in c.get("monster_types", ()),
    47: lambda c: "fusion" in c.get("monster_types", ()),
    48: lambda c: c["kind"] == "trap",
    49: lambda c: c["kind"] == "spell",
    50: lambda c: True,
}

def _cstr(data: bytes, off: int) -> str:
    return data[off:data.index(b"\0", off)].decode("cp1252", "replace")


def _localized(data: bytes, pool: int, table: int, row: int) -> str:
    return _cstr(data, pool + gba.u32(data, table + 24 * row + 4 * LANG_EN))


def _clean_text(text: str) -> str:
    # "@4" + one byte introduces a list bullet; other "@<digit>" are color codes.
    text = re.sub(r"@4[^@]", "- ", text)
    return re.sub(r"@\d", "", text)


def passcode(data: bytes, card_id: int) -> int | None:
    key = ((card_id * 0x343FD + 0x269EC3) & 0xFFFFFFFF) >> 16 | 0x9EC30000
    digits = "%08X" % (gba.u32(data, PASSCODES + 4 * card_id) ^ key)
    # Placeholder and token entries do not decode to decimal digits.
    return int(digits) if digits.isdigit() and int(digits) else None


def card_art(data: bytes, card_id: int):
    """Returns (width, height, rgba_rows) or None."""
    picture = gba.u16(data, ART_INDEX + 2 * (card_id * 2 + 1))  # 1 = non-Japanese art
    if picture == 0xFFFF:
        return None
    palette = gba.read_palette(data, ART_PALETTES + 128 * picture, 64)
    start = ART_TILES + ART_BYTES * picture
    pixels = []
    for off in range(start, start + ART_BYTES, 6):
        bits = int.from_bytes(data[off:off + 6], "little")
        pixels.extend(palette[(bits >> shift) & 0x3F] for shift in range(0, 48, 6))
    rows = [[None] * ART_SIZE for _ in range(ART_SIZE)]
    for i, color in enumerate(pixels):
        tile, inner = divmod(i, 64)
        ty, tx = divmod(tile, ART_SIZE // 8)
        y, x = divmod(inner, 8)
        rows[ty * 8 + y][tx * 8 + x] = color
    return ART_SIZE, ART_SIZE, rows


def _record(data: bytes, card_id: int):
    """(database id, art variant, flags, atk, def, level, race, attribute, kind, subtype, pad)"""
    return struct.unpack_from("<11H", data, STATS + 22 * card_id)


def _card(data: bytes, card_id: int, code: int, rec) -> dict:
    _, _, _, atk, dfn, level, race, attribute, kind, sub, _ = rec
    text = _clean_text(_localized(data, TEXT_POOL, TEXT_OFFSETS, card_id))
    card = {
        "id": str(code),
        "passcode": code,
        "name": _localized(data, NAME_POOL, NAME_OFFSETS, card_id),
        "kind": "monster",
        "text": text,
        "rarity": "common",
        "market_value": 0,
    }
    if kind == KIND_SPELL:
        card.update(kind="spell", spell_type=SPELL_TYPES[sub])
    elif kind == KIND_TRAP:
        card.update(kind="trap", trap_type=TRAP_TYPES[sub])
    else:
        types = list(KIND_MONSTER[kind])
        if text.startswith("FLIP:"):
            types.append("flip")
        card.update(
            monster_types=types,
            attribute=ATTRIBUTES[attribute],
            race=RACES[race],
            level=level,
            atk=0 if atk == UNKNOWN_STAT else atk,
            **{"def": 0 if dfn == UNKNOWN_STAT else dfn},
        )
    return card


def _boosters(data: bytes, ids: dict[int, str], cards: dict[str, dict]) -> list[dict]:
    """ids maps database id -> pack card id. Sets card rarity from the first set listing it."""
    boosters, rated = [], set()
    for i in range(PACK_COUNT):
        price, per_pack, total, name_id, _, _ = struct.unpack_from("<6H", data, PACK_TABLE + 16 * i)
        listing = gba.ptr(data, PACK_TABLE + 16 * i + 12)
        booster = {
            "id": f"wc2006_{i:02d}",
            "name": _localized(data, UI_POOL, UI_OFFSETS, name_id + PACK_STRING_DELTA),
            "msrp": price,
            "wholesale": price * 3 // 5,  # not in the ROM; shop-sim default
            "cards_per_pack": per_pack,
            # Slot odds are not mapped in the ROM; these are shop-sim defaults.
            "slots": [
                {"count": per_pack - 1, "pool": "common"},
                {"count": 1, "weights": {"rare": 70, "super": 20, "ultra": 9, "secret": 1}},
            ],
        }
        if listing is None:
            booster["cards"] = [k for k, c in cards.items() if CATEGORY_PACKS[i](c)]
            boosters.append(booster)
            continue
        members, rarities = [], {}
        for n in range(total):
            dbid, code = struct.unpack_from("<HH", data, listing + 4 * n)
            card_id = ids.get(dbid)
            # 0x05 is an extra alternate-art pull of a card listed again at 0x08.
            if card_id is None or code == 0x05:
                continue
            rarity = RARITIES[code]
            if card_id not in rarities:
                members.append(card_id)
                rarities[card_id] = rarity
            if card_id not in rated:
                cards[card_id]["rarity"] = rarity
                rated.add(card_id)
        booster["cards"] = members
        booster["card_rarities"] = rarities  # rarity within this set
        boosters.append(booster)
    return boosters


def _banlists(data: bytes, ids: dict[int, str]) -> list[dict]:
    lists = []
    for i, list_id in enumerate(BANLIST_IDS):
        off = gba.ptr(data, BANLIST_TABLE + 8 * i)
        limits = {}
        for n in range(gba.u32(data, BANLIST_TABLE + 8 * i + 4)):
            dbid, copies = struct.unpack_from("<HH", data, off + 4 * n)
            if dbid in ids:
                limits[ids[dbid]] = copies  # 0 forbidden, 1 limited, 2 semi-limited
        lists.append({"id": list_id, "limits": limits})
    return lists


def extract(data: bytes, with_art: bool = True) -> dict:
    cards: dict[str, dict] = {}
    art = {}
    ids: dict[int, str] = {}       # database id -> card id
    by_name: dict[str, str] = {}
    for card_id in range(1, N_RECORDS):
        rec = _record(data, card_id)
        code = passcode(data, card_id)
        if code is None or rec[8] == KIND_TOKEN:
            continue
        name = _localized(data, NAME_POOL, NAME_OFFSETS, card_id)
        # Alternate artworks are extra records; keep the first of each card.
        key = by_name.get(name) or (str(code) if str(code) in cards else None)
        if key is None:
            key = str(code)
            cards[key] = _card(data, card_id, code, rec)
            by_name[name] = key
            if with_art:
                picture = card_art(data, card_id)
                if picture:
                    art[key] = picture
        ids.setdefault(rec[0], key)
    boosters = _boosters(data, ids, cards)
    return {
        "cards": list(cards.values()),
        "art": art,
        "boosters": boosters,
        "banlists": _banlists(data, ids),
    }
