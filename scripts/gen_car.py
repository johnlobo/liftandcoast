#!/usr/bin/env python3
"""Draws assets/src/car.png: the car seen from above in 8 directions (N, NE, ... NW).

Each frame is 8x16 Mode 0 pixels. A pixel is twice as wide as tall on screen, so
the frame is a 16x16 square there. Frames are opaque: the car only drives on
asphalt, so the background is asphalt and no mask is needed.

    python3 scripts/gen_car.py && ../../bin/glasnost build
"""
import json
import math
import struct
import zlib
from pathlib import Path

ASSETS = Path(__file__).resolve().parents[1] / "assets"
WIDTH, HEIGHT, FRAMES = 8, 16, 8
BLACK, ASPHALT, DARK_RED, RED, YELLOW = 0, 2, 3, 4, 6     # pens

# (pen, x0, y0, x1, y1) in screen lines from the centre, nose up; last one wins.
PARTS = [
    (BLACK, -5, -6, 5, -2), (BLACK, -5, 2, 5, 7),         # wheels
    (RED, -3, -6, 3, 7),                                  # body
    (DARK_RED, -5, -8, 5, -6), (DARK_RED, -5, 6, 5, 8),   # wings
    (YELLOW, -2, -1, 2, 3),                               # helmet
]


def pen_at(x, y):
    pen = ASPHALT
    for p, x0, y0, x1, y1 in PARTS:
        if x0 <= x < x1 and y0 <= y < y1:
            pen = p
    return pen


def pixel(frame, px, py):
    """Commonest pen of a 4x2 sample grid inside the pixel, rotated to car space."""
    angle = math.radians(45 * frame)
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
    for f in (5, 6, 7):                                   # exact mirrors: SW, W, NW
        base[f] = [row[::-1] for row in base[FRAMES - f]]
    return base


def main():
    values = json.loads((ASSETS / "palette.json").read_text())["values"]
    rgb = [bytes((0, 128, 255)[n] for n in (v // 3 % 3, v // 9, v % 3)) for v in values]
    rows = b"".join(b"\0" + b"".join(rgb[p] for frame in art for p in frame[y])
                    for art in [frames()] for y in range(HEIGHT))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    (ASSETS / "src/car.png").write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", WIDTH * FRAMES, HEIGHT, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    main()
