#!/usr/bin/env python3
"""Writes circuits.s: the tables of every circuit, from the list of its corners.

A circuit is a closed path over a grid of 5 x 3 cells, clockwise, without crossings. Its last
straight is the bottom one, driven to the west: it has the finish line and the pit lane.
To add a circuit, add an entry to CIRCUITS.

    python3 scripts/gen_circuits.py && ../../bin/glasnost build
"""
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
COLUMNS = (2, 19, 36, 53, 70)         # left byte of each column of cells
ROWS = (2, 63, 124)                   # top line of each row
WIDTH, HEIGHT = 8, 32                 # of the track: bytes, lines
LANES_X, LANES_Y = (0, 3, 6), (2, 12, 22)     # cars in a cell, from its left and top
LINES = 4                             # a byte is as wide as 4 lines are tall
WP_MAX = 16                           # entries of each table of common.inc
PIT = 40                              # bytes of the pit lane, when they fit
NORTH, EAST, SOUTH, WEST = 0, 4, 8, 12
STEP = {NORTH: (0, -1), EAST: (1, 0), SOUTH: (0, 1), WEST: (-1, 0)}

SMOOTH, NORMAL, ROUGH = 0, 1, 2     # asphalt: the row of tyre_rate that wears the tyres

# name, (column, row) of the corners from the first one after the line, speed of each
# corner in steps (may have a fraction: n / 16), fuel of a race, laps, asphalt
CIRCUITS = [
    ("LA U", [(0, 2), (0, 0), (1, 0), (1, 1), (3, 1), (3, 0), (4, 0), (4, 2)],
     [5, 4, 3, 2, 2, 3, 4, 5], 30000, 12, NORMAL),
    ("SERPIENTE", [(0, 2), (0, 0), (1, 0), (1, 1), (2, 1), (2, 0), (3, 0), (3, 1), (4, 1), (4, 2)],
     [5, 4, 3, 2, 2, 3, 3, 2, 3, 4], 26500, 12, ROUGH),
    ("OVALO", [(0, 2), (0, 0), (4, 0), (4, 2)],
     [5, 4, 5, 4], 30900, 12, SMOOTH),
    ("ZIGZAG", [(1, 2), (1, 1), (0, 1), (0, 0), (2, 0), (2, 1), (3, 1), (3, 0), (4, 0), (4, 2)],
     [3, 2, 2, 4, 3, 2, 2, 3, 4, 5], 26100, 12, ROUGH),
    ("HORQUILLAS", [(0, 2), (0, 0), (1, 0), (1, 1), (2, 1), (2, 0), (4, 0), (4, 1), (3, 1), (3, 2)],
     [5, 4, 3, 2, 2, 4, 3, 2, 2, 4], 26500, 12, SMOOTH),
]


# Map of the strategy screen: where it starts, bytes between columns of the grid, lines between its rows
# and lines of a horizontal stroke (a vertical one is a byte wide)
MAP_X, MAP_Y, MAP_COL, MAP_ROW, MAP_LINE = 60, 21, 3, 10, 3


def sign(v):
    return (v > 0) - (v < 0)


def heading(a, b):
    return {v: k for k, v in STEP.items()}[(sign(b[0] - a[0]), sign(b[1] - a[1]))]


def lane_coordinate(direction, cell, lane):
    """Of a car in a lane (0 right .. 2 left) of a straight, across it."""
    if direction in (NORTH, SOUTH):
        return COLUMNS[cell[0]] + LANES_X[2 - lane if direction == NORTH else lane]
    return ROWS[cell[1]] + LANES_Y[2 - lane if direction == EAST else lane]


class Circuit:
    def __init__(self, name, corners, speeds, fuel, laps, asphalt):
        # Waypoint i ends straight i; the last straight ends at the first corner of the list.
        nodes = corners[1:] + corners[:1]
        self.name, self.nodes, self.fuel, self.laps = name, nodes, fuel, laps
        self.asphalt = asphalt
        assert asphalt in (SMOOTH, NORMAL, ROUGH), name
        self.speeds = speeds[1:] + speeds[:1]
        n = len(nodes)
        assert n <= WP_MAX and len(speeds) == n, name
        assert all(2 <= v <= 5 for v in speeds), name       # MIN_SPEED, and turn_dist is tuned to 5
        assert 1 <= laps <= 15, name                        # LAPS_MAX
        assert 0 < fuel < 65536 and len(name) <= 13, name
        self.dirs = [heading(nodes[i - 1], nodes[i]) for i in range(n)]
        assert self.dirs[-1] == WEST and nodes[-1][1] == nodes[-2][1] == len(ROWS) - 1, name
        self.wp = []                              # [lane][waypoint] = (x, y)
        for lane in range(3):
            row = []
            for i in range(n):
                ends, starts = self.dirs[i], self.dirs[(i + 1) % n]
                assert (starts - ends) % 16 in (4, 12), name
                a, b = lane_coordinate(ends, nodes[i], lane), lane_coordinate(starts, nodes[i], lane)
                row.append((a, b) if ends in (NORTH, SOUTH) else (b, a))
            self.wp.append(row)
        self.lengths = []                         # how much longer a straight is a lane to the left
        for i, d in enumerate(self.dirs):
            axis = 0 if d in (EAST, WEST) else 1
            grows = self.wp[1][i][axis] - self.wp[0][i][axis]
            self.lengths.append(grows * (LINES if axis == 0 else 1) * sum(STEP[d]))
        left, right = sorted(COLUMNS[c[0]] for c in (nodes[-1], nodes[-2]))
        free = right - 4 - (left + WIDTH + 4)     # between the inner corners
        self.pit = min(PIT, free)
        self.pit_x = (left + WIDTH + right) // 2 - self.pit // 2
        self.line_x = self.pit_x + self.pit // 2
        self.places = [self.pit_x + 7 + (2 * car + 1) * (self.pit - 14) // 8 - 1 for car in range(4)]

    def boxes(self):
        out = []
        for a, b in zip(self.nodes[-1:] + self.nodes, self.nodes):
            x0, x1 = sorted((COLUMNS[a[0]], COLUMNS[b[0]]))
            y0, y1 = sorted((ROWS[a[1]], ROWS[b[1]]))
            w = x1 - x0 + WIDTH
            while w > 0:                          # cpct_drawSolidBox_asm: 64 bytes at most
                out.append((x0, y0, min(w, 40), y1 - y0 + HEIGHT, "ASPHALT_BYTE"))
                x0, w = x0 + 40, w - 40
        x, y = self.pit_x, ROWS[-1] - 16
        out.append((x + 4, y, self.pit - 8, 16, "ASPHALT_BYTE"))
        out.append((x + 7, y + 12, self.pit - 14, 4, "GRASS_BYTE"))
        for car, place in enumerate(self.places):     # garages, with the colour of the team
            out.append((place - 1, y - 10, 4, 10, "ASPHALT_BYTE"))
            out.append((place - 1, y - 12, 4, 2, f"TEAM_{car}"))
        return out

    def map_boxes(self):
        """The shape of the circuit, small: a stroke for each straight."""
        out = []
        for a, b in zip(self.nodes[-1:] + self.nodes, self.nodes):
            x0, x1 = sorted((MAP_X + MAP_COL * a[0], MAP_X + MAP_COL * b[0]))
            y0, y1 = sorted((MAP_Y + MAP_ROW * a[1], MAP_Y + MAP_ROW * b[1]))
            out.append((x0, y0, x1 - x0 + 1, y1 - y0 + MAP_LINE, "TEXT_BYTE"))
        return out

    def corners(self):
        outer, inner = [], []
        n = len(self.nodes)
        for i, (c, r) in enumerate(self.nodes):
            (ax, ay), (bx, by) = STEP[self.dirs[i]], STEP[self.dirs[(i + 1) % n]]
            right, below = bx - ax > 0, by - ay > 0          # side of the inside of the corner
            quadrant = ("N" if below else "S") + ("W" if right else "E")
            x, y = COLUMNS[c], ROWS[r]
            outer.append(("OUTER", x if right else x + WIDTH, y if below else y + HEIGHT, quadrant))
            inner.append(("INNER", x + WIDTH if right else x, y + HEIGHT if below else y, quadrant))
        return outer + inner

    def asm(self, k):
        def table(values):
            values = list(values)
            values += [0] * (WP_MAX - len(values))
            return "    .db " + ", ".join(map(str, values))
        high = (self.fuel + 255) // 256
        out = [f"circuit_{k}:", f"    .dw circuit_{k}_boxes, circuit_{k}_corners, circuit_{k}_name, {self.fuel}",
               f"    .db {self.laps}, {-(-high // 24)}, {len(self.nodes)}, {self.line_x}, {self.asphalt}",
               f"    .db {self.pit_x}, {self.pit_x + self.pit}, " + ", ".join(map(str, self.places))]
        for axis in (0, 1):
            out += [table(p[axis] for p in self.wp[lane]) for lane in range(3)]
        out += [table(self.dirs), table(self.lengths), table(round(16 * v) for v in self.speeds)]
        out += [f"circuit_{k}_boxes:"] + [f"    PANEL_BOX {x}, {y}, {w}, {h}, {b}" for x, y, w, h, b in self.boxes()]
        out += ["    .db PANEL_END", f"circuit_{k}_corners:"]
        out += [f"    CORNER_{kind} {x}, {y}, {q}" for kind, x, y, q in self.corners()]
        out += [f"    CORNER {self.pit_x + 4}, {ROWS[-1] - 16}, NE, RAMP_W, RAMP_H, game_ramp",
                f"    CORNER {self.pit_x + self.pit - 4}, {ROWS[-1] - 16}, NW, RAMP_W, RAMP_H, game_ramp",
                "    .db TRACK_END", f'circuit_{k}_name: .asciz "{self.name.center(13)}"', f"circuit_{k}_map:"]
        out += [f"    PANEL_BOX {x}, {y}, {w}, {h}, {b}" for x, y, w, h, b in self.map_boxes()]
        out += ["    .db PANEL_END", ""]
        return out


def circuits():
    return [Circuit(*c) for c in CIRCUITS]


def main():
    assert len(CIRCUITS) <= 14                # HUD_NAME + number must not reach HUD_PRESS
    out = [";; Written by scripts/gen_circuits.py: do not edit.", ".module game_circuits", '.include "common.inc"',
           "", ".area _CODE", "", "circuits_count:: .db %d" % len(CIRCUITS), "circuits::"]
    out += [f"    .dw circuit_{k}" for k in range(len(CIRCUITS))]
    out += ["circuit_maps::"] + [f"    .dw circuit_{k}_map" for k in range(len(CIRCUITS))] + [""]
    for k, circuit in enumerate(circuits()):
        out += circuit.asm(k)
    (PROJECT / "circuits.s").write_text("\n".join(out))


if __name__ == "__main__":
    main()
