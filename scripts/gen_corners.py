#!/usr/bin/env python3
"""Draws assets/src/corner_*.png: the rounded corners of the track.

Each tile is the square between a corner of the track and a quarter circle, with that
corner at NW, NE, SW and SE in this order. Outer tiles put grass over the corner of the
asphalt; inner ones put asphalt over the corner of the grass.

    python3 scripts/gen_corners.py && ../../bin/glasnost build
"""
import json

from gen_car import ASSETS, write_png

GRASS, ASPHALT = 0, 2                 # pens
RADIUS = 24                           # lines
INNER_W, OUTER_W = 8, 12              # pixels; the inner tile is cut, as two of them share a
                                      # strip of grass 8 bytes wide


def tile(width, corner, ground, quadrant):
    """A pixel is 2 lines wide: it belongs to the corner when its centre is off the circle."""
    east, south = quadrant & 1, quadrant >> 1
    rows = []
    for py in range(RADIUS):
        row = []
        for px in range(width):
            x, y = 2 * px + 1, py + .5
            dx = RADIUS - (2 * width - x if east else x)
            dy = RADIUS - (RADIUS - y if south else y)
            row.append(corner if dx * dx + dy * dy > RADIUS * RADIUS else ground)
        rows.append(row)
    return rows


def main():
    values = json.loads((ASSETS / "palette.json").read_text())["values"]
    for name, width, corner, ground in (("inner", INNER_W, ASPHALT, GRASS), ("outer", OUTER_W, GRASS, ASPHALT)):
        tiles = [tile(width, corner, ground, q) for q in range(4)]
        write_png(ASSETS / f"src/corner_{name}.png", [sum((t[y] for t in tiles), []) for y in range(RADIUS)], values)


if __name__ == "__main__":
    main()
