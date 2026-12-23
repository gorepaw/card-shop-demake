#!/usr/bin/env python3
"""Generate the original placeholder art in engine/assets/ (CC0-1.0).

Standard library only. Run from anywhere: python tools/art/gen_placeholders.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "engine" / "assets"
sys.path.insert(0, str(ROOT / "tools" / "importer"))
sys.dont_write_bytecode = True
from gba import write_png  # noqa: E402


# --- palette (15-bit friendly: every channel is a multiple of 8) -------------
def rgb(h):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


PAL = {
    "ink": rgb("201828"), "shadow": rgb("483850"), "slate": rgb("686878"),
    "grey": rgb("9898A0"), "silver": rgb("C8C8C8"), "white": rgb("F8F8F0"),
    "wood0": rgb("583020"), "wood1": rgb("885030"), "wood2": rgb("B87840"),
    "wood3": rgb("D8A060"), "wood4": rgb("E8C080"), "cream": rgb("F0E0B0"),
    "skin0": rgb("804830"), "skin1": rgb("B87050"), "skin2": rgb("E8A878"),
    "skin3": rgb("F8D0A8"), "red0": rgb("882830"), "red1": rgb("D04840"),
    "gold0": rgb("B88020"), "gold1": rgb("F0C040"), "green0": rgb("286040"),
    "green1": rgb("489850"), "green2": rgb("88C860"), "teal0": rgb("206870"),
    "teal1": rgb("48A0A0"), "blue0": rgb("283870"), "blue1": rgb("4868B8"),
    "blue2": rgb("78A8E0"), "sky": rgb("B8E0F0"), "plum0": rgb("583878"),
    "plum1": rgb("9060A8"), "wall": rgb("D8C8A0"),
}
CLEAR = (0, 0, 0, 0)


class Img:
    def __init__(self, w, h, fill=None):
        self.w, self.h = w, h
        c = PAL[fill] if fill else CLEAR
        self.p = [[c] * w for _ in range(h)]

    def set(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.p[y][x] = PAL[c] if isinstance(c, str) else c

    def get(self, x, y):
        return self.p[y][x] if 0 <= x < self.w and 0 <= y < self.h else CLEAR

    def rect(self, x, y, w, h, c):
        for j in range(y, y + h):
            for i in range(x, x + w):
                self.set(i, j, c)

    def box(self, x, y, w, h, c, edge="ink"):
        self.rect(x, y, w, h, edge)
        self.rect(x + 1, y + 1, w - 2, h - 2, c)

    def bevel(self, x, y, w, h, c, light, dark, edge="ink"):
        """Outlined block lit from the top-left."""
        self.box(x, y, w, h, c, edge)
        self.rect(x + 1, y + 1, w - 2, 1, light)
        self.rect(x + 1, y + 1, 1, h - 2, light)
        self.rect(x + 1, y + h - 2, w - 2, 1, dark)
        self.rect(x + w - 2, y + 1, 1, h - 2, dark)

    def art(self, x, y, rows, key):
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in key:
                    self.set(x + i, y + j, key[ch])

    def outline(self, c="ink"):
        add = [(x, y) for y in range(self.h) for x in range(self.w)
               if self.get(x, y)[3] == 0 and any(
                   self.get(x + a, y + b)[3] and self.get(x + a, y + b) != PAL[c]
                   for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
        for x, y in add:
            self.set(x, y, c)

    def blit(self, src, x, y):
        for j in range(src.h):
            for i in range(src.w):
                if src.p[j][i][3]:
                    self.set(x + i, y + j, src.p[j][i])

    def mirrored(self):
        m = Img(self.w, self.h)
        m.p = [list(reversed(r)) for r in self.p]
        return m

    def save(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        write_png(path, self.w, self.h, self.p)


# --- characters --------------------------------------------------------------
# 12-wide heads. H/h hair, L hair light, S/s skin, E eye, G glasses.
HEADS = {
    "short": {
        "down": ["...HHHHHH...", ".HHLLHHHHHH.", ".HLLHHHHHHh.", "HHHHHHHHHHhh",
                 "HHSHHHSHHShh", "HSSSSSSSSSsh", ".SSESSSSESs.", ".SSESSSSESs.",
                 ".sSSSSSSSss.", "...sSSSSs..."],
        "side": ["...HHHHHH...", "..HHHHLLHHH.", ".HHHHLLHHHHh", ".HHHHHHHHHHh",
                 ".SHHHHHHHHhh", ".SSSSHHHHhhh", ".SESSSSsHhh.", "SSESSSssHh..",
                 ".SSSSSSss...", "..sSSSs....."],
        "up": ["...HHHHHH...", ".HHLLHHHHHH.", ".HLLHHHHHHh.", "HHHHHHHHHHhh",
               "HHHHHHHHHHhh", "HHHHHHHHHHhh", "HHHHHHHHHhhh", ".HHHHHHHhhh.",
               ".shhhhhhhhs.", "...sSSSSs..."],
    },
    "spiky": {
        "down": [".H..HH..H...", ".HHHHHHHHHH.", "HHLLHHHHHHhH", ".HLHHHHHHHh.",
                 "HHHSHHHSHHhh", "HSSSSHSSSSsh", ".SSESSSSESs.", ".SSESSSSESs.",
                 ".sSSSSSSSss.", "...sSSSSs..."],
        "side": ["....H..H..H.", "..HHHHHHHHH.", ".HHHLLHHHHHH", ".HHHHHHHHHh.",
                 "HSHHHHHHHHHH", ".SSSSHHHHhh.", ".SESSSSsHhhh", "SSESSSssHh..",
                 ".SSSSSSss...", "..sSSSs....."],
        "up": [".H..HH..H...", ".HHHHHHHHHH.", "HHLLHHHHHHhH", ".HLHHHHHHHh.",
               "HHHHHHHHHHhh", ".HHHHHHHHHh.", "HHHHHHHHHhhh", ".HHHHHHHhhh.",
               ".sHshhshHhs.", "...sSSSSs..."],
    },
    "long": {
        "down": ["...HHHHHH...", ".HHLLHHHHHH.", "HHLLHHHHHHhh", "HHHHHHHHHHhh",
                 "HHHHSSSHHHhh", "HHSSSSSSSShh", "HHSESSSSEShh", "HHSESSSSEShh",
                 "HHsSSSSSSshh", "HH.sSSSSs.hh", "Hh........hh"],
        "side": ["...HHHHHH...", "..HHHHLLHHH.", ".HHHHLLHHHHh", ".HHHHHHHHHHh",
                 ".SSHHHHHHHHh", ".SSSSHHHHHhh", ".SESSsHHHHhh", "SSESSsHHHhhh",
                 ".SSSSSHHHhhh", "..sSSsHHhhh.", "......Hhhh.."],
        "up": ["...HHHHHH...", ".HHLLHHHHHH.", "HHLLHHHHHHhh", "HHHHHHHHHHhh",
               "HHHHHHHHHHhh", "HHHHHHHHHHhh", "HHHHHHHHHhhh", "HHHHHHHHHhhh",
               "HHHHHHHHhhhh", "HHHHHHHhhhhh", ".hhhhhhhhhh."],
    },
    "puffs": {
        "down": [".HH......HH.", "HLLH....HLLh", "HHHHHHHHHHhh", ".hHHLLHHHhh.",
                 ".HHHHHHHHHh.", ".HSSSSSSSSh.", ".SSESSSSESs.", ".SSESSSSESs.",
                 ".sSSSSSSSss.", "...sSSSSs..."],
        "side": [".......HHH..", "......HLLHh.", "...HHHHHHHh.", "..HHLLHHHhh.",
                 ".HHHHHHHHHh.", ".SSSSHHHHhh.", ".SESSSSsHhh.", "SSESSSssHh..",
                 ".SSSSSSss...", "..sSSSs....."],
        "up": [".HH......HH.", "HLLH....HLLh", "HHHHHHHHHHhh", ".hHHLLHHHhh.",
               ".HHHHHHHHHh.", ".HHHHHhHHhh.", ".HHHHHhHHhh.", ".HHHHHhHhhh.",
               ".shhhhhhhhs.", "...sSSSSs..."],
    },
    "bald": {
        "down": ["...SSSSSS...", ".SSSSSSSSSS.", ".SWWSSSSSSs.", "HSWSSSSSSSsh",
                 "HHSSSSSSSShh", "HSHHSSSSHHsh", ".GGGGSSGGGG.", ".GSEGGGGESG.",
                 ".sGGSSSSGGs.", "...HHHHHh..."],
        "side": ["...SSSSSS...", "..SSSWWSSSS.", ".SSSSSSSSSSs", ".SSSSSSSSHHh",
                 ".SSSSSSHHHHh", ".SHHSSSHHHhh", "GGGGGGGsHhh.", "SGEGSSssHh..",
                 ".GGGSSSss...", "..HHHHh....."],
        "up": ["...SSSSSS...", ".SSSSSSSSSS.", ".SWWSSSSSSs.", "SSWSSSSSSSss",
               "HSSSSSSSSShh", "HHSSSSSSSShh", "HHHHSSSSHhhh", ".HHHHHHHhhh.",
               ".shhhhhhhhs.", "...sSSSSs..."],
    },
}


def character(spec, direction, step):
    """One 16x24 frame. step: 0 stand, 1 and 2 walk."""
    side = direction in ("left", "right")
    view = "side" if side else direction
    img = Img(16, 24)
    short = spec.get("short", False)
    bob = 1 if step else 0
    head_y = (3 if short else 1) + bob
    torso_y = head_y + 10
    torso_h = 5 if short else 6
    leg_y = torso_y + torso_h
    key = {"T": spec["top"][0], "t": spec["top"][1], "P": spec["legs"][0],
           "p": spec["legs"][1], "B": spec.get("shoes", "shadow")}
    skin, skin_s = spec["skin"]
    top, top_s = spec["top"]
    pants, pants_s = spec["legs"]
    shoe = spec.get("shoes", "shadow")
    end = 23  # exclusive: planted feet end on row 22, outline on 23

    # legs
    if side:
        if step == 0:
            img.rect(6, leg_y, 4, end - leg_y - 1, pants)
            img.rect(9, leg_y, 1, end - leg_y - 1, pants_s)
            img.rect(5, end - 1, 5, 1, shoe)
        else:
            front, back = (pants, pants_s) if step == 1 else (pants_s, pants)
            img.rect(6, leg_y - 1, 4, 2, pants)
            n = end - leg_y - 2
            for k in range(n + 1):
                img.rect(5 - min(k, 1), leg_y + k, 2, 1, front)
                img.rect(9 + min(k, 1), leg_y + k, 2, 1, back)
            img.rect(3, end - 1, 3, 1, shoe)
            img.rect(10, end - 1 - (1 if n else 0), 3, 1, shoe)
    else:
        for i, x in enumerate((5, 9)):
            lifted = step == i + 1
            bottom = end - (1 if lifted else 0)
            img.rect(x, leg_y - 1, 2, bottom - leg_y, pants if i == 0 else pants_s)
            img.rect(x - (1 if i == 0 else 0), bottom - 1, 3, 1, shoe)
        img.rect(5, leg_y - 1, 6, 1, pants)

    # torso and arms
    if side:
        img.rect(5, torso_y, 6, torso_h, top)
        img.rect(9, torso_y, 2, torso_h, top_s)
        swing = {0: 0, 1: -2, 2: 2}[step]
        for k in range(4):
            ax = 7 + (swing * k) // 3
            img.rect(ax, torso_y + 1 + k, 2, 1, top_s if k < 3 else skin)
    else:
        img.rect(4, torso_y, 8, torso_h, top)
        img.rect(10, torso_y, 2, torso_h, top_s)
        for i, x in enumerate((2, 12)):
            d = 0 if step == 0 else (-1 if step == i + 1 else 0)
            img.rect(x, torso_y + 1, 2, 3 + d, top if i == 0 else top_s)
            img.rect(x, torso_y + 4 + d, 2, 1, skin if i == 0 else skin_s)

    # outfit details
    extra = spec.get("extra")
    if extra == "apron":
        a, a_s = "green1", "green0"
        if direction == "down":
            img.rect(6, torso_y, 1, 2, a)
            img.rect(9, torso_y, 1, 2, a_s)
            img.rect(5, torso_y + 2, 6, torso_h, a)
            img.rect(10, torso_y + 2, 1, torso_h, a_s)
            img.rect(6, torso_y + 4, 4, 1, a_s)
            img.set(9, torso_y + 2, "gold1")
        elif direction == "up":
            img.rect(6, torso_y, 1, 3, a_s)
            img.rect(9, torso_y, 1, 3, a_s)
            img.rect(4, torso_y + 3, 8, 1, a)
            img.rect(7, torso_y + 4, 2, 2, a_s)
        else:
            img.rect(5, torso_y + 2, 2, torso_h, a)
            img.rect(7, torso_y + 3, 4, 1, a_s)
    elif extra == "backpack":
        if direction == "down":
            img.rect(5, torso_y, 1, 4, "red0")
            img.rect(10, torso_y, 1, 4, "red0")
        elif direction == "up":
            img.bevel(4, torso_y, 8, torso_h + 1, "red1", "skin2", "red0")
            img.rect(6, torso_y + 3, 4, 1, "red0")
        else:
            img.bevel(9, torso_y, 5, torso_h, "red1", "skin2", "red0")
    elif extra == "deckbox":
        if direction == "down":
            img.rect(5, leg_y - 2, 6, 1, "ink")
            img.box(10, leg_y - 3, 4, 5, "gold1")
        elif direction == "up":
            img.rect(5, leg_y - 2, 6, 1, "ink")
        elif direction == "left":
            img.box(8, leg_y - 3, 4, 5, "gold1")
        else:
            img.box(4, leg_y - 3, 4, 5, "gold1")
    elif extra == "tie" and direction == "down":
        img.rect(6, torso_y, 4, 1, "white")
        img.rect(7, torso_y + 1, 2, 4, "red1")
    elif extra == "hoodie":
        if direction == "down":
            img.set(7, torso_y + 1, "cream")
            img.set(8, torso_y + 1, "cream")
            img.rect(6, torso_y + 3, 4, 1, top_s)
        elif direction == "up":
            img.rect(5, torso_y, 6, 2, top_s)
            img.rect(6, torso_y + 2, 4, 1, top_s)
        else:
            img.rect(9, torso_y, 3, 3, top_s)
    elif extra == "vest" and direction == "down":
        img.rect(7, torso_y, 2, torso_h, "cream")
        img.set(7, torso_y + 2, "wood1")
        img.set(7, torso_y + 4, "wood1")
    elif extra == "bag":
        if direction == "down":
            for k in range(torso_h):
                img.set(5 + k, torso_y + k, "wood0")
            img.box(9, leg_y - 2, 5, 4, "wood2")
        elif direction == "up":
            for k in range(torso_h):
                img.set(10 - k, torso_y + k, "wood0")
            img.box(2, leg_y - 2, 5, 4, "wood2")
        else:
            img.box(6, leg_y - 3, 5, 5, "wood2")

    # head
    hair, hair_s, hair_l = spec["hair"]
    hkey = {"H": hair, "h": hair_s, "L": hair_l, "S": skin, "s": skin_s,
            "E": "ink", "G": "slate", "W": "white"}
    img.art(2, head_y, HEADS[spec["head"]][view], hkey)
    # chin shadow separates head from torso
    if direction == "down":
        img.rect(6, torso_y, 4, 1, skin_s)
    img.outline()
    return img.mirrored() if direction == "right" else img


def sheet(spec):
    img = Img(48, 96)
    for row, d in enumerate(("down", "left", "right", "up")):
        for col in range(3):
            img.blit(character(spec, d, col), col * 16, row * 24)
    return img


FAIR, TAN, DEEP = ("skin3", "skin2"), ("skin2", "skin1"), ("skin1", "skin0")
BLACK = ("shadow", "ink", "slate")
BROWN = ("wood1", "wood0", "wood2")
BLOND = ("gold1", "gold0", "cream")
GINGER = ("red1", "red0", "skin2")
GREY = ("silver", "grey", "white")

PLAYER = dict(head="short", hair=BROWN, skin=FAIR, top=("white", "silver"),
              legs=("blue0", "ink"), shoes="wood0", extra="apron")
CUSTOMERS = [
    dict(head="puffs", hair=BLACK, skin=TAN, top=("green2", "green1"), short=True,
         legs=("plum1", "plum0"), shoes="white", extra="hoodie"),
    dict(head="spiky", hair=BLOND, skin=FAIR, top=("teal1", "teal0"),
         legs=("slate", "shadow"), shoes="white", extra="backpack"),
    dict(head="short", hair=BLACK, skin=DEEP, top=("wood2", "wood1"),
         legs=("shadow", "ink"), shoes="wood0", extra="vest"),
    dict(head="long", hair=GINGER, skin=FAIR, top=("plum1", "plum0"),
         legs=("shadow", "ink"), shoes="silver", extra="deckbox"),
    dict(head="long", hair=BROWN, skin=TAN, top=("red1", "red0"),
         legs=("blue2", "blue1"), shoes="wood1", extra="bag"),
    dict(head="bald", hair=GREY, skin=FAIR, top=("green0", "shadow"),
         legs=("wood1", "wood0"), shoes="ink", extra="tie"),
]


# --- tiles -------------------------------------------------------------------
def planks(base, seam, light, joints):
    t = Img(16, 16, base)
    for row in range(4):
        y = row * 4
        t.rect(0, y + 3, 16, 1, seam)
        t.rect(0, y, 16, 1, light)
        t.rect(joints[row], y, 1, 3, seam)
    return t


def wall_face():
    t = Img(16, 16, "wall")
    for x in (3, 11):
        t.rect(x, 0, 1, 16, "cream")
    t.rect(0, 0, 16, 1, "wood4")
    return t


def tiles():
    out = []

    def add(name, t):
        out.append((name, t))

    add("floor_a", planks("wood3", "wood2", "wood4", (3, 11, 6, 14)))
    add("floor_b", planks("wood3", "wood2", "wood4", (9, 1, 13, 5)))
    t = Img(16, 16, "blue1")
    for y in range(16):
        for x in range(16):
            if (x % 8, y % 8) in ((1, 1), (5, 5)):
                t.set(x, y, "blue2")
            elif (x % 8, y % 8) in ((5, 1), (1, 5)):
                t.set(x, y, "blue0")
    add("floor_play_area", t)

    t = Img(16, 16, "shadow")
    t.rect(0, 10, 16, 1, "ink")
    t.rect(0, 11, 16, 3, "wood2")
    t.rect(0, 11, 16, 1, "wood4")
    t.rect(0, 14, 16, 1, "wood1")
    t.rect(0, 15, 16, 1, "ink")
    add("wall_top", t)

    add("wall_face", wall_face())
    t = wall_face()
    t.bevel(1, 2, 14, 13, "wood2", "wood4", "wood0")
    t.rect(3, 4, 10, 9, "blue2")
    t.rect(3, 4, 10, 3, "sky")
    for k in range(4):
        t.set(4 + k, 8 - k, "white")
        t.set(8 + k, 12 - k, "white")
    t.rect(7, 4, 2, 9, "wood2")
    t.rect(3, 8, 10, 1, "wood2")
    add("wall_face_window", t)

    t = wall_face()  # fanned blank cards on a dark poster
    t.box(2, 1, 12, 14, "plum0")
    t.bevel(3, 5, 5, 7, "teal1", "sky", "teal0")
    t.bevel(8, 5, 5, 7, "red1", "skin2", "red0")
    t.bevel(5, 3, 6, 8, "cream", "white", "gold0")
    t.art(6, 5, ["..Y.", ".YYY", "..Y.", "...."], {"Y": "gold0"})
    t.rect(4, 13, 8, 1, "gold1")
    add("wall_face_poster_a", t)

    t = wall_face()  # generic "play day" notice: star and text bars
    t.box(2, 1, 12, 14, "gold1")
    t.art(5, 2, ["..WW..", "..WW..", "WWWWWW", ".WWWW.", ".W..W."], {"W": "red1"})
    t.rect(4, 8, 8, 2, "blue0")
    t.rect(4, 11, 8, 1, "wood0")
    t.rect(5, 13, 6, 1, "wood0")
    add("wall_face_poster_b", t)

    t = wall_face()
    t.rect(0, 8, 16, 8, "wood2")
    t.rect(0, 8, 16, 1, "wood4")
    t.rect(0, 9, 16, 1, "wood0")
    for x in (0, 8):
        t.rect(x + 1, 11, 6, 3, "wood1")
        t.rect(x + 1, 13, 6, 1, "wood3")
    t.rect(0, 15, 16, 1, "ink")
    add("wall_base_trim", t)

    t = wall_face()
    t.box(1, 0, 14, 16, "wood0")
    t.bevel(2, 1, 12, 15, "red1", "skin2", "red0")
    t.box(4, 3, 8, 6, "sky")
    t.set(5, 4, "white")
    t.set(6, 4, "white")
    t.set(5, 5, "white")
    t.box(4, 10, 8, 4, "red0")
    t.rect(11, 9, 2, 2, "gold1")
    add("door_closed", t)

    t = wall_face()
    t.box(1, 0, 14, 16, "wood0")
    t.rect(2, 1, 12, 15, "sky")
    t.rect(2, 10, 12, 6, "silver")
    t.rect(2, 9, 12, 1, "green1")
    t.rect(2, 1, 4, 15, "red0")
    t.rect(2, 1, 1, 15, "red1")
    t.rect(6, 1, 1, 15, "ink")
    add("door_open", t)

    t = planks("wood3", "wood2", "wood4", (3, 11, 6, 14))
    t.bevel(1, 3, 14, 10, "green0", "green1", "ink")
    for x in range(4, 12, 2):
        for y in (6, 8):
            t.set(x + (y // 2) % 2, y, "green2")
    add("doormat", t)

    t = wall_face()
    t.box(1, 0, 14, 16, "wood0")
    t.bevel(2, 1, 12, 15, "slate", "grey", "shadow")
    t.box(4, 3, 8, 5, "cream")
    t.rect(5, 5, 6, 1, "red1")
    t.rect(11, 9, 2, 2, "silver")
    t.rect(4, 13, 8, 1, "shadow")
    add("backroom_door", t)

    t = Img(16, 16, "red0")
    for y in range(16):
        for x in range(16):
            d = abs((x % 8) - 3.5) + abs((y % 8) - 3.5)
            if d == 3:
                t.set(x, y, "gold0")
            elif d <= 1:
                t.set(x, y, "red1")
    add("rug", t)
    return out


# --- furniture ---------------------------------------------------------------
def shelf_empty():
    t = Img(32, 32)
    t.bevel(0, 0, 32, 32, "wood2", "wood4", "wood1")
    t.rect(1, 3, 30, 1, "wood1")
    for y in (5, 14, 23):  # three 28x7 recesses, each fits a row of 8x10 icons
        t.rect(2, y - 1, 28, 8, "wood0")
        t.rect(2, y - 1, 28, 1, "ink")
        t.rect(2, y + 7, 28, 1, "wood4")
    return t


def counter():
    t = Img(48, 24)
    t.bevel(0, 0, 48, 11, "wood4", "cream", "wood3")
    t.bevel(0, 10, 48, 14, "wood2", "wood3", "wood1")
    for x in (3, 18, 33):
        t.bevel(x, 13, 12, 8, "wood1", "wood0", "wood3", "wood1")
    return t


def register():
    t = Img(16, 16)
    t.bevel(3, 0, 10, 6, "shadow", "slate", "ink")
    t.rect(5, 2, 6, 2, "green2")
    t.rect(7, 5, 2, 2, "shadow")
    t.bevel(1, 6, 14, 9, "silver", "white", "grey")
    for y in (8, 10):
        for x in (3, 6, 9):
            t.rect(x, y, 2, 1, "shadow")
    t.rect(12, 8, 2, 3, "red1")
    t.rect(2, 12, 12, 1, "slate")
    t.rect(7, 13, 2, 1, "gold1")
    return t


def singles_case():
    t = Img(32, 24)
    t.bevel(0, 0, 32, 17, "sky", "white", "blue2")
    cols = ("red1", "plum1", "teal1", "gold1", "green1", "wood2")
    for r, y in enumerate((3, 9)):
        for i in range(5):
            x = 3 + i * 6
            t.box(x, y, 4, 5, cols[(i + r * 2) % 6])
            t.set(x + 1, y + 1, "white")
    for x, y in ((2, 3), (3, 2), (4, 2)):
        t.set(x, y, "white")
    t.bevel(0, 16, 32, 8, "wood2", "wood4", "wood0")
    t.rect(13, 19, 6, 2, "gold1")
    return t


def terminal():
    t = Img(16, 24)
    t.bevel(1, 0, 14, 13, "cream", "white", "wood4")
    t.box(3, 2, 10, 8, "green0")
    t.rect(4, 3, 5, 1, "green2")
    t.rect(4, 5, 7, 1, "green2")
    t.rect(4, 7, 3, 1, "green2")
    t.set(11, 11, "green2")
    t.rect(5, 13, 6, 2, "wood4")
    t.bevel(0, 14, 16, 5, "cream", "white", "wood4")
    for x in range(2, 14, 2):
        t.set(x, 16, "slate")
    t.bevel(1, 18, 14, 6, "wood1", "wood2", "wood0")
    t.rect(3, 22, 10, 2, "ink")
    return t


def play_table():
    t = Img(32, 24)
    for x in (2, 27):
        t.box(x, 16, 3, 8, "wood1")
    t.bevel(0, 0, 32, 18, "wood2", "wood4", "wood1")
    t.bevel(3, 2, 26, 13, "teal0", "ink", "teal1")
    t.rect(5, 8, 22, 1, "teal1")
    for x in (7, 13, 19):
        for y in (4, 10):
            t.rect(x, y, 4, 1, "teal1")
            t.rect(x, y + 2, 4, 1, "teal1")
            t.rect(x, y, 1, 3, "teal1")
            t.rect(x + 3, y, 1, 3, "teal1")
    return t


def stool():
    t = Img(16, 16)
    for x in (4, 10):
        t.box(x, 8, 3, 8, "wood1")
    t.rect(6, 12, 4, 1, "wood0")
    t.art(2, 2, ["...kkkkkk...", ".kkLRRRRRkk.", "kRLLRRRRRRrk", "kRRRRRRRRRrk",
                 "krRRRRRRRrrk", ".kkrrrrrrkk.", "...kkkkkk..."],
          {"k": "ink", "R": "red1", "r": "red0", "L": "skin2"})
    return t


def plant():
    t = Img(16, 24)
    t.art(1, 1, [
        "......LL......", "..LL.LGGg.....", ".LGGgLGggLLL..", ".gGGGgGgLGGGg.",
        "..ggGGGLGGgg..", "LLL.gGLGGg.LL.", "LGGGLGGGgLLGGg", ".gGGGGgGLGGGg.",
        "..gggGGGGgggg.", "....ggGGgg....", "......gg......"],
        {"L": "green2", "G": "green1", "g": "green0"})
    t.rect(7, 12, 2, 3, "green0")
    t.outline()
    t.bevel(2, 14, 12, 4, "red1", "skin2", "red0")
    t.bevel(3, 17, 10, 7, "red1", "skin2", "red0")
    return t


def crate():
    t = Img(16, 16)
    t.bevel(0, 1, 16, 15, "wood3", "wood4", "wood1")
    t.rect(1, 5, 14, 1, "wood0")
    t.bevel(2, 7, 12, 7, "wood2", "wood1", "wood3", "wood1")
    for k in range(10):
        t.set(3 + k, 12 - k // 2, "wood0")
    for p in ((2, 3), (13, 3)):
        t.set(*p, "shadow")
    return t


def box_display():
    t = Img(16, 16)
    t.box(6, 11, 4, 4, "slate")
    t.bevel(3, 13, 10, 3, "grey", "silver", "slate")
    t.bevel(1, 0, 14, 5, "blue2", "sky", "blue1")
    for x in (3, 6, 9):
        t.box(x, 2, 4, 5, "gold1")
    t.bevel(1, 5, 14, 8, "blue1", "blue2", "blue0")
    t.art(6, 6, ["..Y..", ".YWY.", "YWWWY", ".YWY.", "..Y.."], {"Y": "gold1", "W": "white"})
    return t


def pack_icon():
    t = Img(8, 10)
    t.art(0, 0, [
        "kkkkkkkk", "kwswswsk", "kkkkkkkk", "kwwssggk", "kwsswsgk",
        "kswwwsgk", "kssswggk", "ksssgggk", "kgsgsgsk", "kkkkkkkk"],
        {"k": "ink", "w": "white", "s": "silver", "g": "grey"})
    return t


def deck_icon():
    t = Img(8, 10)
    t.bevel(0, 1, 8, 9, "red1", "skin2", "red0")
    t.rect(1, 0, 6, 1, "ink")
    t.rect(1, 1, 6, 2, "cream")
    t.rect(1, 3, 6, 1, "ink")
    t.art(2, 5, [".YY.", "YYYY", ".YY."], {"Y": "gold1"})
    return t


def tin_icon():
    t = Img(8, 10)
    t.art(0, 0, [
        ".kkkkkk.", "kwwssggk", "kkkkkkkk", "kBbbbddk", "kBbyybdk",
        "kByyyydk", "kBbyybdk", "kBbbbddk", "kwsssggk", ".kkkkkk."],
        {"k": "ink", "w": "white", "s": "silver", "g": "grey", "B": "blue2",
         "b": "blue1", "d": "blue0", "y": "gold1"})
    return t


def furniture():
    items = [("shelf_empty", shelf_empty(), 0, 0), ("counter", counter(), 32, 0),
             ("singles_case", singles_case(), 80, 0),
             ("play_table", play_table(), 80, 32), ("terminal", terminal(), 112, 0),
             ("plant", plant(), 112, 32), ("register", register(), 0, 32),
             ("stool", stool(), 16, 32), ("crate", crate(), 32, 32),
             ("box_display", box_display(), 48, 32), ("pack_icon", pack_icon(), 0, 48),
             ("deck_icon", deck_icon(), 8, 48), ("tin_icon", tin_icon(), 16, 48)]
    atlas, meta = Img(128, 64), {}
    for name, im, x, y in items:
        atlas.blit(im, x, y)
        meta[name] = [x, y, im.w, im.h]
    return atlas, meta


# --- UI ----------------------------------------------------------------------
def ui():
    atlas = Img(64, 24)

    win = Img(24, 24)
    win.box(0, 0, 24, 24, "blue1")
    win.box(1, 1, 22, 22, "cream", "blue2")
    win.rect(2, 21, 20, 1, "blue0")
    win.rect(21, 2, 1, 20, "blue0")
    win.box(3, 3, 18, 18, "white", "blue0")
    for x, y in ((0, 0), (23, 0), (0, 23), (23, 23)):
        win.set(x, y, CLEAR)
    for x, y in ((1, 1), (22, 1), (1, 22), (22, 22)):
        win.set(x, y, "ink")
    for x, y in ((3, 3), (20, 3), (3, 20), (20, 20)):
        win.set(x, y, "blue2")

    cur = Img(8, 8)
    cur.art(0, 0, ["kk......", "kwkk....", "kwwwkk..", "kwwwwwkk",
                   "kwsssskk", "kssskk..", "kskk....", "kk......"],
            {"k": "ink", "w": "gold1", "s": "gold0"})

    bub = Img(16, 16)
    bub.art(0, 0, ["....kkkkkkkk....", "..kkwwwwwwwwkk..", ".kwwwwwwwwwwwwk."]
            + ["kwwwwwwwwwwwwwwk"] * 10
            + [".kwwwwwwwwwwwsk.", "..kksssssssskk..", "....kkkkkkkk...."],
            {"k": "ink", "w": "white", "s": "silver"})

    alert = Img(8, 8)
    alert.art(0, 0, ["..kkkk..", "..kLRk..", "..kRRk..", "..kRRk..",
                     "..kkkk..", "..kLRk..", "..kRRk..", "..kkkk.."],
              {"k": "ink", "R": "red1", "L": "skin2"})

    coin = Img(8, 8)
    coin.art(0, 0, ["..kkkk..", ".kwyyyk.", "kwyooyyk", "kyyoyyok",
                    "kyyoyyok", "kyyooyok", ".kyyyok.", "..kkkk.."],
             {"k": "ink", "w": "white", "y": "gold1", "o": "gold0"})

    meta = {}
    for name, im, x, y in (("window", win, 0, 0), ("bubble", bub, 24, 0),
                           ("cursor", cur, 40, 0), ("alert", alert, 48, 0),
                           ("coin", coin, 56, 0)):
        atlas.blit(im, x, y)
        meta[name] = [x, y, im.w, im.h]
    return atlas, meta


# --- font --------------------------------------------------------------------
# Rows top to bottom, '/' separated. Rows 0-6 sit on the baseline; 7-8 descend.
GLYPHS = {
    " ": "...", "!": "#/#/#/#/#/./#", '"': "#.#/#.#",
    "#": ".#.#./.#.#./#####/.#.#./#####/.#.#./.#.#.",
    "$": "..#../.####/#.#../.###./..#.#/####./..#..",
    "%": "##..#/##..#/...#./..#../.#.../#..##/#..##",
    "&": ".##../#..#./#.#../.#.../#.#.#/#..#./.##.#",
    "'": "#/#", "(": ".#/#./#./#./#./#./.#", ")": "#./.#/.#/.#/.#/.#/#.",
    "*": "...../..#../#.#.#/.###./#.#.#/..#..",
    "+": "...../..#../..#../#####/..#../..#..",
    ",": "../../../../../.#/.#/#.", "-": "..../..../..../####",
    ".": "././././././#", "/": "....#/....#/...#./..#../.#.../#..../#....",
    "0": ".###./#...#/#..##/#.#.#/##..#/#...#/.###.",
    "1": "..#../.##../..#../..#../..#../..#../.###.",
    "2": ".###./#...#/....#/...#./..#../.#.../#####",
    "3": "####./....#/....#/.###./....#/....#/####.",
    "4": "...#./..##./.#.#./#..#./#####/...#./...#.",
    "5": "#####/#..../####./....#/....#/#...#/.###.",
    "6": "..##./.#.../#..../####./#...#/#...#/.###.",
    "7": "#####/....#/...#./..#../.#.../.#.../.#...",
    "8": ".###./#...#/#...#/.###./#...#/#...#/.###.",
    "9": ".###./#...#/#...#/.####/....#/...#./.##..",
    ":": "././#/././#", ";": "../../.#/../../.#/.#/#.",
    "<": "...#/..#./.#../#.../.#../..#./...#", "=": "..../..../####/..../####",
    ">": "#.../.#../..#./...#/..#./.#../#...",
    "?": ".###./#...#/....#/...#./..#../...../..#..",
    "@": ".###./#...#/#.###/#.#.#/#.###/#..../.###.",
    "A": ".###./#...#/#...#/#####/#...#/#...#/#...#",
    "B": "####./#...#/#...#/####./#...#/#...#/####.",
    "C": ".###./#...#/#..../#..../#..../#...#/.###.",
    "D": "###../#..#./#...#/#...#/#...#/#..#./###..",
    "E": "#####/#..../#..../####./#..../#..../#####",
    "F": "#####/#..../#..../####./#..../#..../#....",
    "G": ".###./#...#/#..../#.###/#...#/#...#/.####",
    "H": "#...#/#...#/#...#/#####/#...#/#...#/#...#",
    "I": "###/.#./.#./.#./.#./.#./###",
    "J": "..###/...#./...#./...#./...#./#..#./.##..",
    "K": "#...#/#..#./#.#../##.../#.#../#..#./#...#",
    "L": "#..../#..../#..../#..../#..../#..../#####",
    "M": "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#",
    "N": "#...#/#...#/##..#/#.#.#/#..##/#...#/#...#",
    "O": ".###./#...#/#...#/#...#/#...#/#...#/.###.",
    "P": "####./#...#/#...#/####./#..../#..../#....",
    "Q": ".###./#...#/#...#/#...#/#.#.#/#..#./.##.#",
    "R": "####./#...#/#...#/####./#.#../#..#./#...#",
    "S": ".####/#..../#..../.###./....#/....#/####.",
    "T": "#####/..#../..#../..#../..#../..#../..#..",
    "U": "#...#/#...#/#...#/#...#/#...#/#...#/.###.",
    "V": "#...#/#...#/#...#/#...#/#...#/.#.#./..#..",
    "W": "#...#/#...#/#...#/#.#.#/#.#.#/#.#.#/.#.#.",
    "X": "#...#/#...#/.#.#./..#../.#.#./#...#/#...#",
    "Y": "#...#/#...#/.#.#./..#../..#../..#../..#..",
    "Z": "#####/....#/...#./..#../.#.../#..../#####",
    "[": "##/#./#./#./#./#./##", "\\": "#..../#..../.#.../..#../...#./....#/....#",
    "]": "##/.#/.#/.#/.#/.#/##", "^": "..#../.#.#./#...#",
    "_": "...../...../...../...../...../...../#####", "`": "#./.#",
    "a": "...../...../.###./....#/.####/#...#/.####",
    "b": "#..../#..../####./#...#/#...#/#...#/####.",
    "c": "...../...../.###./#..../#..../#...#/.###.",
    "d": "....#/....#/.####/#...#/#...#/#...#/.####",
    "e": "...../...../.###./#...#/#####/#..../.###.",
    "f": "..##/.#../####/.#../.#../.#../.#..",
    "g": "...../...../.####/#...#/#...#/#...#/.####/....#/.###.",
    "h": "#..../#..../####./#...#/#...#/#...#/#...#",
    "i": ".#./.../##./.#./.#./.#./###",
    "j": "...#/..../..##/...#/...#/...#/...#/#..#/.##.",
    "k": "#.../#.../#..#/#.#./##../#.#./#..#",
    "l": "##./.#./.#./.#./.#./.#./###",
    "m": "...../...../##.#./#.#.#/#.#.#/#.#.#/#.#.#",
    "n": "...../...../####./#...#/#...#/#...#/#...#",
    "o": "...../...../.###./#...#/#...#/#...#/.###.",
    "p": "...../...../####./#...#/#...#/#...#/####./#..../#....",
    "q": "...../...../.####/#...#/#...#/#...#/.####/....#/....#",
    "r": "..../..../#.##/##../#.../#.../#...",
    "s": "...../...../.####/#..../.###./....#/####.",
    "t": ".#../.#../####/.#../.#../.#../..##",
    "u": "...../...../#...#/#...#/#...#/#...#/.####",
    "v": "...../...../#...#/#...#/#...#/.#.#./..#..",
    "w": "...../...../#...#/#.#.#/#.#.#/#.#.#/.#.#.",
    "x": "...../...../#...#/.#.#./..#../.#.#./#...#",
    "y": "...../...../#...#/#...#/#...#/#...#/.####/....#/.###.",
    "z": "...../...../#####/...#./..#../.#.../#####",
    "{": "..#/.#./.#./#../.#./.#./..#", "|": "#/#/#/#/#/#/#",
    "}": "#../.#./.#./..#/.#./.#./#..", "~": "...../...../.#.../#.#.#/...#.",
}
FONT_LINE, FONT_BASE = 10, 7


def font():
    chars = [chr(c) for c in range(32, 127)]
    cw, ch, cols = 6, 10, 16
    atlas = Img(cw * cols, ch * ((len(chars) + cols - 1) // cols))
    lines = []
    for i, c in enumerate(chars):
        rows = GLYPHS[c].split("/")
        w, h = len(rows[0]), len(rows)
        assert all(len(r) == w for r in rows) and w <= 5 and h <= 9, c
        x, y = (i % cols) * cw, (i // cols) * ch
        atlas.art(x, y, rows, {"#": (255, 255, 255, 255)})
        adv = w + 1
        lines.append(f"char id={ord(c)} x={x} y={y} width={w} height={h} "
                     f"xoffset=0 yoffset=0 xadvance={adv} page=0 chnl=15")
    head = [
        'info face="pixel5x7" size=10 bold=0 italic=0 charset="" unicode=1 stretchH=100 '
        'smooth=0 aa=1 padding=0,0,0,0 spacing=1,1 outline=0',
        f"common lineHeight={FONT_LINE} base={FONT_BASE} scaleW={atlas.w} "
        f"scaleH={atlas.h} pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4",
        'page id=0 file="pixel5x7.png"',
        f"chars count={len(chars)}",
    ]
    return atlas, "\n".join(head + lines) + "\n"


LICENSE = """# Asset license

Everything in this directory is original placeholder art generated by
`tools/art/gen_placeholders.py`. It is released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (CC0-1.0).
"""


def write_text(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def main():
    sheet(PLAYER).save(OUT / "sprites" / "player.png")
    cust = Img(288, 96)
    for i, spec in enumerate(CUSTOMERS):
        cust.blit(sheet(spec), i * 48, 0)
    cust.save(OUT / "sprites" / "customers.png")

    tl = tiles()
    atlas = Img(128, 16 * ((len(tl) + 7) // 8))
    for i, (_, t) in enumerate(tl):
        atlas.blit(t, i % 8 * 16, i // 8 * 16)
    atlas.save(OUT / "tiles" / "shop_tiles.png")
    write_text(OUT / "tiles" / "shop_tiles.json", json.dumps(
        {"tile_size": 16, "columns": 8, "tiles": {n: i for i, (n, _) in enumerate(tl)}},
        indent=1) + "\n")

    for folder, name, (img, meta) in (("sprites", "furniture", furniture()),
                                      ("ui", "ui", ui())):
        img.save(OUT / folder / f"{name}.png")
        write_text(OUT / folder / f"{name}.json", json.dumps(meta, indent=1) + "\n")

    img, fnt = font()
    img.save(OUT / "fonts" / "pixel5x7.png")
    write_text(OUT / "fonts" / "pixel5x7.fnt", fnt)
    write_text(OUT / "LICENSE.md", LICENSE)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
