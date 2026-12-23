"""Yu-Gi-Oh! The Eternal Duelist Soul (USA), game code AY5E.

Extracts English card data, art and booster lists from the user's own dump.
Offsets and encodings are documented in eds_usa.md.
"""
from __future__ import annotations

import struct

import gba

KEY = "eds-usa"

N_RECORDS = 821            # record 0 is a placeholder
NAMES = 0x22C720           # char[N_RECORDS][64]
TEXTS = 0x2461A0           # char[N_RECORDS][480]
ART_TILES = 0x2A6500       # 72x80, 6 bits per pixel
ART_PALETTES = 0x608360    # 64 BGR555 colors per record
STATS = 0x621DE0           # u32[N_RECORDS], bit-packed
CARD_NUMBERS = 0x622AB4    # u16[N_RECORDS]
PASSCODES = 0x623120       # u32[N_RECORDS], big-endian BCD
PACK_TABLE = 0x1A562C      # 28 x {u32 pointer, u32 pack number}
PACK_COUNT = 28
PACK_TIERS = 8             # {u32 pointer, u32 count} per tier

ART_WIDTH, ART_HEIGHT = 72, 80
ART_BYTES = ART_WIDTH * ART_HEIGHT * 6 // 8

ATTRIBUTES = {1: "light", 2: "dark", 3: "water", 4: "fire", 5: "earth", 6: "wind"}
RACES = dict(enumerate((
    "dragon", "zombie", "fiend", "pyro", "sea_serpent", "rock", "machine", "fish",
    "dinosaur", "insect", "beast", "beast_warrior", "plant", "aqua", "warrior",
    "winged_beast", "fairy", "spellcaster", "thunder", "reptile"), 1))
RACE_TRAP, RACE_SPELL, RACE_TICKET, RACE_DIVINE = 21, 22, 23, 24
MONSTER_TYPES = {0: ["normal"], 1: ["effect"], 2: ["fusion"], 3: ["ritual"]}
# (subtype bits, flag bit)
SPELL_TYPES = {(0, 0): "normal", (1, 0): "field", (1, 1): "equip",
               (2, 0): "continuous", (2, 1): "quick", (3, 0): "ritual"}
# Pack tier index -> rarity (inferred, see eds_usa.md).
RARITIES = ("secret", "secret", "secret", "secret", "ultra", "super", "rare", "common")
TOKEN_SUFFIX = " Token"


def _cstr(data: bytes, off: int, size: int) -> str:
    return data[off:off + size].split(b"\0", 1)[0].decode("cp1252", "replace").strip()


def passcode(data: bytes, card_id: int) -> int | None:
    digits = data[PASSCODES + 4 * card_id:PASSCODES + 4 * card_id + 4].hex()
    # Cards without an in-game password hold FFFFFFFF.
    return int(digits) if digits.isdigit() and int(digits) else None


def card_art(data: bytes, card_id: int):
    """Returns (width, height, rgba_rows)."""
    palette = gba.read_palette(data, ART_PALETTES + 128 * card_id, 64)
    start = ART_TILES + ART_BYTES * card_id
    pixels = []
    for off in range(start, start + ART_BYTES, 6):
        bits = int.from_bytes(data[off:off + 6], "little")
        pixels.extend(palette[(bits >> shift) & 0x3F] for shift in range(0, 48, 6))
    rows = [[None] * ART_WIDTH for _ in range(ART_HEIGHT)]
    for i, color in enumerate(pixels):
        tile, inner = divmod(i, 64)
        ty, tx = divmod(tile, ART_WIDTH // 8)
        y, x = divmod(inner, 8)
        rows[ty * 8 + y][tx * 8 + x] = color
    return ART_WIDTH, ART_HEIGHT, rows


def _card(data: bytes, card_id: int, card_key: str, code: int | None) -> dict:
    stats = gba.u32(data, STATS + 4 * card_id)
    attribute, level = stats >> 29, stats >> 25 & 0xF
    race, sub = stats >> 20 & 0x1F, stats >> 18 & 3
    atk, dfn = stats >> 9 & 0x1FF, stats & 0x1FF
    name = _cstr(data, NAMES + 64 * card_id, 64)
    text = _cstr(data, TEXTS + 480 * card_id, 480)
    card = {
        "id": card_key,
        "passcode": code,
        "name": name,
        "kind": "monster",
        "text": text,
        "rarity": "common",
        "market_value": 0,
    }
    # For spells and traps the top bit of the ATK field is a subtype flag.
    flag = atk >> 8
    if race == RACE_SPELL:
        card.update(kind="spell", spell_type=SPELL_TYPES[sub, flag])
    elif race == RACE_TRAP:
        trap = "continuous" if sub == 2 else "counter" if sub == 0 and flag else "normal"
        card.update(kind="trap", trap_type=trap)
    else:
        divine = race == RACE_DIVINE
        types = ["effect"] if divine else list(MONSTER_TYPES[sub])
        if "Toon" in name:
            types.append("toon")
        if text.startswith("FLIP"):
            types.append("flip")
        card.update(
            monster_types=types,
            attribute="divine" if divine else ATTRIBUTES[attribute],
            race="divine_beast" if divine else RACES[race],
            level=level,
            atk=atk * 10,
            **{"def": dfn * 10},
        )
    return card


def _boosters(data: bytes, ids: dict[int, str], cards: dict[str, dict]) -> list[dict]:
    """ids maps card number -> pack card id. Sets card rarity from the first set listing it."""
    boosters, rated = [], set()
    for i in range(PACK_COUNT):
        tiers = gba.ptr(data, PACK_TABLE + 8 * i)
        number = gba.u32(data, PACK_TABLE + 8 * i + 4)
        members, rarities = [], {}
        # Rarest tier first, so a card listed twice keeps its higher rarity.
        for tier in range(PACK_TIERS):
            listing = gba.ptr(data, tiers + 8 * tier)
            if listing is None:
                continue
            for n in range(gba.u32(data, tiers + 8 * tier + 4)):
                card_id = ids.get(gba.u16(data, listing + 2 * n))
                if card_id is None or card_id in rarities:
                    continue
                members.append(card_id)
                rarities[card_id] = RARITIES[tier]
                if card_id not in rated:
                    cards[card_id]["rarity"] = RARITIES[tier]
                    rated.add(card_id)
        boosters.append({
            "id": f"eds_{number:03d}",
            "name": f"EDS Set {number}",  # in-game pack names are not mapped
            # Prices and odds are not mapped; these are shop-sim defaults.
            "msrp": 100,
            "wholesale": 60,
            "cards_per_pack": 5,
            "slots": [
                {"count": 4, "pool": "common"},
                {"count": 1, "weights": {"rare": 70, "super": 20, "ultra": 9, "secret": 1}},
            ],
            "cards": members,
            "card_rarities": rarities,  # rarity within this set
        })
    return boosters


def extract(data: bytes, with_art: bool = True) -> dict:
    cards: dict[str, dict] = {}
    art = {}
    ids: dict[int, str] = {}      # card number -> card id
    by_name: dict[str, str] = {}
    for card_id in range(1, N_RECORDS):
        name = _cstr(data, NAMES + 64 * card_id, 64)
        race = gba.u32(data, STATS + 4 * card_id) >> 20 & 0x1F
        if race == RACE_TICKET or name.endswith(TOKEN_SUFFIX):
            continue
        number = gba.u16(data, CARD_NUMBERS + 2 * card_id)
        # Alternate artworks are extra records; keep the first of each card.
        key = by_name.get(name)
        if key is None:
            code = passcode(data, card_id)
            key = str(code) if code else f"eds-{number}"
            cards[key] = _card(data, card_id, key, code)
            by_name[name] = key
            if with_art:
                art[key] = card_art(data, card_id)
        ids[number] = key
    boosters = _boosters(data, ids, cards)
    return {"cards": list(cards.values()), "art": art, "boosters": boosters}
