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


# Duel UI graphics (see eds_usa.md "Duel UI"). All uncompressed 4bpp.
TRANSPARENT = (0, 0, 0, 0)
OBJ_PAL = 0x67793C          # OBJ palette 0 / BG palette 1: card back, cursor, deck pile
FRAME_PAL = 0x67795C        # OBJ palette 1 / BG palette 2: card frames
CURSOR_CELLS = 0x67797C     # 4 x 32x32 OBJ cells (16 tiles each, 1D mapping)
CARD_BACK_CELLS = 0x67817C  # same layout: upright, two flip steps, sideways
FRAME_CELLS = {             # same layout, one block per card kind
    "normal": 0x67897C, "effect": 0x67917C, "fusion": 0x67997C,
    "ritual": 0x67A17C, "trap": 0x67A97C, "spell": 0x67B17C}
DECK_PILE = 0x67B97C        # 4x4 BG tiles, row-major
FIELD_SHEET = 0x67BB7C      # tile sheet with sparse tilemap (duel BG1)
TERRAIN_TABLE = 0x86550     # u32 pointers to 4x4-tile sheets (duel BG0)
TERRAIN_COUNT = 15
FIELD_ROWS = range(9, 31)   # map rows the field sheet uses (cols 0-29)
DIGITS = 0x67E6BC           # 6 sets x 10 tiles; palette 0x67E4BC
DIGITS_PAL = 0x67E4BC
HUD_PAL = 0x67EE3C          # "LP" (2 tiles) at +0x20, phase letters at +0x60
SMALL_FONT = 0x63842C       # 0-9, ATK (2 tiles), DEF (2 tiles), ?, x
SMALL_FONT_PAL = 0x63840C
ICON_PALS = 0x198950        # u32 ptr per attribute 1-6, 0, then spell, trap, divine
ICON_TILES = 0x19897C       # same order, 16x16 OBJ tiles
TYPE_ICONS = 0x1989D4       # 6 sheet pointers: counter field equip continuous quickplay ritual
RACE_ICONS = 0x1989F0       # 20 sheet pointers, race order 1-20
TYPE_ICON_TILES = 0x637394  # 8x8 duel versions, same order; palette 0x637454
TYPE_ICON_PAL = 0x637454
SPELL_TRAP_TYPES = ("counter", "field", "equip", "continuous", "quickplay", "ritual")
PHASES = ("dp", "sp", "m1", "bp", "m2", "ep")
CMD_ICONS = 0x67FC5C        # 16 x 16x16 OBJ cells (2x2 tiles, 1D); 13 used; palette 0x67FC3C
CMD_ICONS_PAL = 0x67FC3C
CMD_LABELS = 0x68047C       # 16 x 32x16 OBJ cells (4x2 tiles), same order; palette 0x68045C
CMD_LABELS_PAL = 0x68045C
# Command order (bit order of the duel's command mask, see eds_usa.md).
COMMANDS = ("view", "def_pos", "atk_pos", "flip", "set", "summon", "activate", "attack",
            "draw", "surrender", "fusion", "sp_summon", "sp_summon_def")
MARKERS = 0x68487C          # 3 sets x 3 frames of 16x16 OBJ cells; palette 0x68467C
MARKERS_PAL = 0x68467C
MARKER_NAMES = ("sword", "shield", "shield_x")
PROMPTS = 0x68187C          # A x5 frames, B x5 frames (16x16); YES, NO (32x16) at +0x600
PROMPTS_PAL = 0x68167C
WAIT = 0x68559C             # 2 frames of 64x32 (8x4 tiles); palette 0x68557C
WAIT_PAL = 0x68557C
ZONE_LOCKED = 0x684EFC      # 16x16 BG tiles (2x2, row-major), BG palette 1 (= OBJ_PAL)
FIELD_TERRAIN_FN = 0x8300   # Thumb function: card number -> terrain index (0 = none)


def _pal(data: bytes, off: int) -> list:
    pal = gba.read_palette(data, off, 16)
    pal[0] = TRANSPARENT
    return pal


def _tiles(data: bytes, off: int, wt: int, ht: int, pal_off: int, glyph_w: int = 8):
    """Row-major 4bpp tiles -> (w, h, rows). glyph_w < 8 keeps the left part of each tile."""
    px = gba.tiles_to_indices(data[off:off + wt * ht * 32], wt, ht)
    pal = _pal(data, pal_off)
    rows = [[pal[i] for x, i in enumerate(r) if x % 8 < glyph_w] for r in px]
    return len(rows[0]), len(rows), rows


def _cell(data: bytes, base: int, n: int, pal_off: int):
    """n-th 32x32 OBJ cell of a block."""
    return _tiles(data, base + n * 512, 4, 4, pal_off)


def _sheet(data: bytes, off: int) -> dict:
    """Tile sheet: u16 colors x4, palette, u16 tiles x4, tiles, u16 cells x4,
    cells {u16 pos (x | y << 8), u16 tile (bits 10/11 flip)}."""
    colors = gba.u16(data, off)
    t = off + 8 + 2 * colors
    n_tiles = gba.u16(data, t)
    c = t + 8 + 32 * n_tiles
    cells = [(gba.u16(data, c + 8 + 4 * i), gba.u16(data, c + 10 + 4 * i))
             for i in range(gba.u16(data, c))]
    return {"pal": _pal(data, off + 8), "tiles": t + 8, "cells": cells}


def _draw_sheet(data: bytes, off: int, canvas=None, x0=0, y0=0):
    """Draws a sheet's cells into a map-sized canvas (64x64 tiles), index 0 transparent."""
    s = _sheet(data, off)
    if canvas is None:
        canvas = {}
    for pos, tile in s["cells"]:
        tx, ty = (pos & 0x3F) - x0, (pos >> 8) - y0
        t = s["tiles"] + 32 * (tile & 0x3FF)
        px = gba.tiles_to_indices(data[t:t + 32], 1, 1)
        for y in range(8):
            for x in range(8):
                i = px[7 - y if tile & 0x800 else y][7 - x if tile & 0x400 else x]
                if i:
                    canvas[tx * 8 + x, ty * 8 + y] = s["pal"][i]
    return canvas


def _render(canvas: dict, w: int, h: int, x0: int = 0, y0: int = 0, under=None):
    rows = [[canvas.get((x0 + x, y0 + y), TRANSPARENT) for x in range(w)] for y in range(h)]
    if under:  # fill transparent pixels from a tiled background (w0, h0, rows0)
        uw, uh, urows = under
        for y, row in enumerate(rows):
            for x, p in enumerate(row):
                if p[3] == 0:
                    row[x] = urows[(y0 + y) % uh][(x0 + x) % uw]
    return w, h, rows


def _sheet_image(data: bytes, off: int):
    cells = _sheet(data, off)["cells"]
    w = 8 * (max(pos & 0x3F for pos, _ in cells) + 1)
    h = 8 * (max(pos >> 8 for pos, _ in cells) + 1)
    return _render(_draw_sheet(data, off), w, h)


def ui_assets(data: bytes) -> dict:
    """Duel-screen graphics -> {name: (w, h, rgba_rows)}. Index 0 is transparent."""
    ui = {}
    for n, name in enumerate(("cursor", "cursor_grab", "cursor_open", "cursor_view")):
        ui[name] = _cell(data, CURSOR_CELLS, n, OBJ_PAL)
    ui["card_back"] = _cell(data, CARD_BACK_CELLS, 0, OBJ_PAL)
    ui["card_back_def"] = _cell(data, CARD_BACK_CELLS, 3, OBJ_PAL)
    for kind, off in FRAME_CELLS.items():
        ui[f"frame_{kind}"] = _cell(data, off, 0, FRAME_PAL)
        ui[f"frame_{kind}_def"] = _cell(data, off, 3, FRAME_PAL)
    ui["deck_pile"] = _tiles(data, DECK_PILE, 4, 4, OBJ_PAL)

    # Field: BG0 repeats a 32x32 terrain under the BG1 zone overlay.
    for i in range(TERRAIN_COUNT):
        ui[f"terrain_{i}"] = _render(_draw_sheet(data, gba.ptr(data, TERRAIN_TABLE + 4 * i)), 32, 32)
    overlay = _draw_sheet(data, FIELD_SHEET, y0=FIELD_ROWS.start)
    fw, fh = 240, 8 * len(FIELD_ROWS)
    ui["field"] = _render(overlay, fw, fh, under=ui["terrain_0"])
    ui["field_overlay"] = _render(overlay, fw, fh)
    # Overlay map coordinates (tiles) relative to FIELD_ROWS.start.
    ui["zone_spell"] = _render(overlay, 32, 32, 5 * 8, 1 * 8)       # opponent row, map row 10
    ui["zone_monster"] = _render(overlay, 32, 32, 5 * 8, 5 * 8)     # opponent row, map row 14
    ui["lp_box_player"] = _render(overlay, 72, 32, 4 * 8, 9 * 8)    # map cols 4-12, rows 18-21
    ui["lp_box_opponent"] = _render(overlay, 72, 32, 17 * 8, 9 * 8)  # map cols 17-25, rows 18-21

    ui["digits"] = _tiles(data, DIGITS, 10, 1, DIGITS_PAL)
    for n in range(1, 6):
        ui[f"digits_{n}"] = _tiles(data, DIGITS + 320 * n, 10, 1, DIGITS_PAL)
    ui["digits_small"] = _tiles(data, SMALL_FONT, 10, 1, SMALL_FONT_PAL, glyph_w=4)
    ui["label_atk"] = _tiles(data, SMALL_FONT + 10 * 32, 2, 1, SMALL_FONT_PAL)
    ui["label_def"] = _tiles(data, SMALL_FONT + 12 * 32, 2, 1, SMALL_FONT_PAL)
    ui["lp_label"] = _tiles(data, HUD_PAL + 0x20, 2, 1, HUD_PAL)
    for n, phase in enumerate(PHASES):
        ui[f"phase_{phase}"] = _tiles(data, HUD_PAL + 0x60 + 32 * n, 1, 1, HUD_PAL)
        ui[f"phase_{phase}_off"] = _tiles(data, HUD_PAL + 0x60 + 32 * (n + 6), 1, 1, HUD_PAL)

    icons = [(f"attr_{ATTRIBUTES[a]}", 4 * a) for a in range(1, 7)]
    icons += [("spell", 0x20), ("trap", 0x24), ("attr_divine", 0x28)]
    for name, slot in icons:
        ui[f"icon_{name}"] = _tiles(data, gba.ptr(data, ICON_TILES + slot), 2, 2,
                                    gba.ptr(data, ICON_PALS + slot))
    for n, kind in enumerate(SPELL_TRAP_TYPES):
        ui[f"icon_{kind}"] = _sheet_image(data, gba.ptr(data, TYPE_ICONS + 4 * n))
        ui[f"icon_{kind}_small"] = _tiles(data, TYPE_ICON_TILES + 32 * n, 1, 1, TYPE_ICON_PAL)
    for race, name in RACES.items():
        ui[f"icon_race_{name}"] = _sheet_image(data, gba.ptr(data, RACE_ICONS + 4 * (race - 1)))

    # Duel commands, battle markers, button prompts. OBJ cells use 1D mapping,
    # which is row-major within a cell, so _tiles reads them directly.
    # Animation frames are exported as <name>, <name>_1, <name>_2, ...
    def frames(name, base, n, wt, ht, pal_off):
        for f in range(n):
            ui[name if f == 0 else f"{name}_{f}"] = _tiles(data, base + f * wt * ht * 32, wt, ht, pal_off)

    for n, cmd in enumerate(COMMANDS):
        ui[f"cmd_{cmd}"] = _tiles(data, CMD_ICONS + 128 * n, 2, 2, CMD_ICONS_PAL)
        ui[f"cmd_{cmd}_label"] = _tiles(data, CMD_LABELS + 256 * n, 4, 2, CMD_LABELS_PAL)
    for n, marker in enumerate(MARKER_NAMES):
        frames(f"marker_{marker}", MARKERS + 384 * n, 3, 2, 2, MARKERS_PAL)
    frames("prompt_a", PROMPTS, 5, 2, 2, PROMPTS_PAL)
    frames("prompt_b", PROMPTS + 5 * 128, 5, 2, 2, PROMPTS_PAL)
    ui["prompt_yes"] = _tiles(data, PROMPTS + 0x600, 4, 2, PROMPTS_PAL)
    ui["prompt_no"] = _tiles(data, PROMPTS + 0x700, 4, 2, PROMPTS_PAL)
    frames("wait", WAIT, 2, 8, 4, WAIT_PAL)
    ui["zone_locked"] = _tiles(data, ZONE_LOCKED, 2, 2, OBJ_PAL)
    return ui


def _thumb_call(data: bytes, entry: int, arg: int, max_steps: int = 256) -> int | None:
    """Runs a small leaf Thumb function from the ROM with r0 = arg; returns r0.

    Only what a compiled switch needs: shifts, add/sub/mov/cmp, PC-relative
    loads, branches, bx lr. None on anything else or when it does not return.
    """
    m = 0xFFFFFFFF
    r = [0] * 8
    r[0] = arg & m
    n = z = c = v = 0
    pc = entry

    def sub(a, b):
        res = (a - b) & m
        return res, res >> 31, int(res == 0), int(a >= b), ((a ^ b) & (a ^ res)) >> 31

    def add(a, b):
        res = (a + b) & m
        return res, res >> 31, int(res == 0), (a + b) >> 32, (~(a ^ b) & (a ^ res) & 0x80000000) >> 31

    for _ in range(max_steps):
        h = gba.u16(data, pc)
        nxt = pc + 2
        op = h >> 11
        if op <= 1:                                   # lsls / lsrs rd, rm, #imm5
            rd, rm, imm = h & 7, h >> 3 & 7, h >> 6 & 31
            if op == 0:
                if imm:
                    c = r[rm] >> (32 - imm) & 1
                res = r[rm] << imm & m
            else:
                imm = imm or 32
                c, res = r[rm] >> (imm - 1) & 1, r[rm] >> imm
            r[rd], n, z = res, res >> 31, int(res == 0)
        elif op == 3:                                 # adds / subs rd, rn, rm|#imm3
            rd, rn, x = h & 7, h >> 3 & 7, h >> 6 & 7
            b = x if h & 0x400 else r[x]
            r[rd], n, z, c, v = (sub if h & 0x200 else add)(r[rn], b)
        elif 4 <= op <= 7:                            # movs / cmp / adds / subs rd, #imm8
            rd, imm = h >> 8 & 7, h & 0xFF
            if op == 4:
                r[rd], n, z = imm, 0, int(imm == 0)
            elif op == 5:
                _, n, z, c, v = sub(r[rd], imm)
            else:
                r[rd], n, z, c, v = (add if op == 6 else sub)(r[rd], imm)
        elif h & 0xFFC0 == 0x4280:                    # cmp rn, rm
            _, n, z, c, v = sub(r[h & 7], r[h >> 3 & 7])
        elif op == 9:                                 # ldr rd, [pc, #imm8 * 4]
            r[h >> 8 & 7] = gba.u32(data, ((pc + 4) & ~3) + 4 * (h & 0xFF))
        elif h >> 12 == 0xD and h >> 8 & 0xF < 14:    # b<cond>
            take = (z, not z, c, not c, n, not n, v, not v, c and not z, not c or z,
                    n == v, n != v, not z and n == v, z or n != v)[h >> 8 & 0xF]
            if take:
                nxt = pc + 4 + 2 * ((h & 0xFF) ^ 0x80) - 0x100
        elif op == 0x1C:                              # b
            nxt = pc + 4 + 2 * ((h & 0x7FF) ^ 0x400) - 0x800
        elif h == 0x4770:                             # bx lr
            return r[0]
        else:
            return None
        pc = nxt
    return None


def ui_meta(data: bytes) -> dict:
    """Non-image duel data for ui.json. "terrain_for": {passcode: terrain index}
    for each field spell, from the game's own card number -> terrain function."""
    terrain_for = {}
    for card_id in range(1, N_RECORDS):
        code = passcode(data, card_id)
        if code is None:
            continue
        terrain = _thumb_call(data, FIELD_TERRAIN_FN, gba.u16(data, CARD_NUMBERS + 2 * card_id))
        if terrain and terrain < TERRAIN_COUNT and str(code) not in terrain_for:
            terrain_for[str(code)] = terrain
    return {"terrain_for": terrain_for}


UI_GLYPH_W = {"digits": 8, **{f"digits_{n}": 8 for n in range(1, 6)}, "digits_small": 4}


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
    result = {"cards": list(cards.values()), "art": art, "boosters": boosters}
    if with_art:
        result["ui"] = ui_assets(data)
        result["ui_glyph_w"] = UI_GLYPH_W
        result["ui_meta"] = ui_meta(data)
    return result
