#!/usr/bin/env python3
"""Draws assets/src/corner_*.png: the rounded corners of the track.

Each tile is the area between a corner of the track and a curve, with that corner at NW, NE, SW and SE in this order. Outer tiles put grass over the corner of the
asphalt; inner ones put asphalt over the corner of the grass.

    python3 scripts/gen_corners.py && ../../bin/glasnost build
"""
import json

from gen_car import ASSETS, write_png

GRASS, ASPHALT = 0, 2                 # pens
OUTER = 12                            # radius of the outer corner, in lines
# Lines of asphalt over each pixel column of an inner corner, from the corner of the grass.
# It is what the cars sweep, and it ends flat: two corners meet there.
INNER = [14, 13, 9, 7, 4, 2, 1, 0]
OUTER_SIZE, INNER_SIZE = (OUTER // 2, OUTER), (len(INNER), max(INNER))     # pixels, lines


def outer(px, py):
    """A pixel is 2 lines wide: it is beyond the arc when its centre is off the circle."""
    return (OUTER - 2 * px - 1) ** 2 + (OUTER - py - .5) ** 2 > OUTER ** 2


def inner(px, py):
    return py < INNER[px]


def tile(size, inside, corner, ground, quadrant):
    """inside(px, py): the pixel, counted from the corner, belongs to it."""
    width, height = size
    east, south = quadrant & 1, quadrant >> 1
    return [[corner if inside(width - 1 - x if east else x, height - 1 - y if south else y) else ground
             for x in range(width)] for y in range(height)]


def main():
    values = json.loads((ASSETS / "palette.json").read_text())["values"]
    ramp = [tile((8, 16), lambda x, y: 2 * x + 1 < y + .5, ASPHALT, GRASS, q) for q in range(4)]
    write_png(ASSETS / "src/ramp.png", [sum((t[y] for t in ramp), []) for y in range(16)], values)
    for name, size, inside, corner, ground in (("inner", INNER_SIZE, inner, ASPHALT, GRASS),
                                               ("outer", OUTER_SIZE, outer, GRASS, ASPHALT)):
        tiles = [tile(size, inside, corner, ground, q) for q in range(4)]
        write_png(ASSETS / f"src/corner_{name}.png", [sum((t[y] for t in tiles), []) for y in range(size[1])], values)


if __name__ == "__main__":
    main()
