#!/usr/bin/env python3
"""Draws assets/src/car.png: one row per team, the car from above in 16 directions, clockwise from N.

Each frame is 6x12 Mode 0 pixels. A pixel is twice as wide as tall on screen, so
the frame is a 12x12 square there. Frames are opaque: the car only drives on
asphalt, so the background is asphalt and no mask is needed.

    python3 scripts/gen_car.py && ../../bin/glasnost build
"""
import json
import math
import struct
import zlib
from pathlib import Path

ASSETS = Path(__file__).resolve().parents[1] / "assets"
WIDTH, HEIGHT, FRAMES = 6, 12, 16
BLACK, ASPHALT, WHITE = 0, 2, 15      # pens
BODY, WING = -1, -2                   # replaced by the pens of each team
TEAMS = [(4, 3), (12, 14), (10, 11), (6, 9)]              # (body, wing)

# (pen, x0, y0, x1, y1) in screen lines from the centre, nose up; last one wins.
PARTS = [
    (BLACK, -4, -4, 4, -1), (BLACK, -4, 2, 4, 5),         # wheels
    (BODY, -2, -5, 2, 5),                                 # body
    (WHITE, -4, -6, 4, -4), (WING, -4, 5, 4, 6),          # front wing, white: the nose; rear wing
    (BLACK, -2, 0, 2, 2),                                 # helmet
]


def pen_at(x, y):
    pen = ASPHALT
    for p, x0, y0, x1, y1 in PARTS:
        if x0 <= x < x1 and y0 <= y < y1:
            pen = p
    return pen


def pixel(frame, px, py):
    """Commonest pen of a 4x2 sample grid inside the pixel, rotated to car space."""
    angle = math.radians(360 / FRAMES * frame)
    votes = {}
    for sx in range(4):
        for sy in range(2):
            x = 2 * px + (sx + .5) / 2 - WIDTH
            y = py + (sy + .5) / 2 - HEIGHT / 2
            u = x * math.cos(angle) + y * math.sin(angle)
            v = -x * math.sin(angle) + y * math.cos(angle)
            pen = pen_at(u, v)
            votes[pen] = votes.get(pen, 0) + 1
    return max(sorted(votes), key=votes.get)


def frames():
    base = [[[pixel(f, x, y) for x in range(WIDTH)] for y in range(HEIGHT)] for f in range(FRAMES)]
    for f in range(FRAMES // 2 + 1, FRAMES):              # exact mirrors: the west half
        base[f] = [row[::-1] for row in base[FRAMES - f]]
    return base


def write_png(path, pens, values):
    """Write rows of pens as an RGB PNG; values are the CPC colours of the palette."""
    rgb = [bytes((0, 128, 255)[n] for n in (v // 3 % 3, v // 9, v % 3)) for v in values]
    rows = b"".join(b"\0" + b"".join(rgb[p] for p in row) for row in pens)
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(pens[0]), len(pens), 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def main():
    values = json.loads((ASSETS / "palette.json").read_text())["values"]
    write_png(ASSETS / "src/car.png",
              [[{BODY: body, WING: wing}.get(p, p) for frame in frames() for p in frame[y]]
               for body, wing in TEAMS for y in range(HEIGHT)], values)


if __name__ == "__main__":
    main()
