#!/usr/bin/env python3
"""Writes tyres.s: the icon of each compound on the strategy screen, a tyre with its letter and a ring in
its colour (S red, M yellow, H white), on the two grounds a row of the screen may have."""
import math
import re
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
CONST = {k: int(v, 0) for k, v in re.findall(r"^([A-Z_0-9]+) *= *(0x[0-9A-Fa-f]+|-?\d+)",
                                             (PROJECT / "common.inc").read_text(), re.M)}
W, H = 12, 22                               # pixels of mode 0, twice as wide as tall, and lines
RUBBER, RING, HOLE = 11.3, 9.6, 7.4         # radii, in lines: of the tyre, of the ring, inside it
BLACK = 0
COLOURS = {"S": 4, "M": 6, "H": 15}         # pens of assets/palette.json: red, yellow, white
LETTERS = {
    "S": (".1111.", "11..11", "11....", ".1111.", "....11", "11..11", ".1111."),
    "M": ("1....1", "11..11", "111111", "1.11.1", "1....1", "1....1", "1....1"),
    "H": ("11..11", "11..11", "11..11", "111111", "11..11", "11..11", "11..11"),
}


def pen_of(byte):
    """Pen of the left pixel of a solid byte."""
    return (byte >> 7 & 1) | (byte >> 3 & 1) << 1 | (byte >> 5 & 1) << 2 | (byte >> 1 & 1) << 3


def mode0(left, right):
    def bits(pen):
        return (pen & 1) << 7 | (pen >> 1 & 1) << 3 | (pen >> 2 & 1) << 5 | (pen >> 3 & 1) << 1
    return bits(left) | bits(right) >> 1


def pixels(compound, ground):
    """H rows of W pens."""
    letter, colour = LETTERS[compound], COLOURS[compound]
    top, left = (H - len(letter)) // 2, (W - len(letter[0])) // 2
    rows = []
    for y in range(H):
        row = []
        for x in range(W):
            r = math.hypot((x + .5) * 2 - W, y + .5 - H / 2)
            pen = ground if r > RUBBER else BLACK if r > RING or r <= HOLE else colour
            if 0 <= y - top < len(letter) and 0 <= x - left < len(letter[0]) and letter[y - top][x - left] == "1":
                pen = colour
            row.append(pen)
        rows.append(row)
    return rows


def icon(compound, ground):
    """The bytes of the sprite, by rows."""
    return [mode0(row[x], row[x + 1]) for row in pixels(compound, ground) for x in range(0, W, 2)]


def source():
    grounds = (pen_of(CONST["GRASS_BYTE"]), pen_of(CONST["PANEL_LINE"]))      # plain, and under the cursor
    names = [f"tyre_icon_{g}_{c}" for g in range(len(grounds)) for c in "SMH"]
    out = [";; Written by scripts/gen_tyres.py: do not edit.", ".module game_tyres", '.include "common.inc"',
           "", ".area _CODE", "", ";; By ground (plain, under the cursor) and compound",
           "tyre_icons:: .dw " + ", ".join(names)]
    for g, ground in enumerate(grounds):
        for c in "SMH":
            data = icon(c, ground)
            out.append(f"tyre_icon_{g}_{c}:")
            out += ["    .db " + ", ".join(f"0x{b:02X}" for b in data[i:i + W // 2]) for i in range(0, len(data), W // 2)]
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    (PROJECT / "tyres.s").write_text(source())
