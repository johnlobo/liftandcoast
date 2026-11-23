"""Plays the built game in BluePixel headless and checks a whole lap of the circuit.

    ../../bin/glasnost build && python3 -m unittest discover -s tests -v

Skipped when the emulator is missing. Environment (optional): GLASNOST_ROOT,
BLUEPIXEL_HEADLESS, BLUEPIXEL_ROMS.
"""
import base64
import os
import re
import sys
import unittest
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
GLASNOST = Path(os.environ.get("GLASNOST_ROOT", PROJECT.parents[1])).resolve()
PIXEL = GLASNOST.parent / "BluePixel"
HEADLESS = Path(os.environ.get("BLUEPIXEL_HEADLESS", PIXEL / "build/bluepixel-headless"))
ROMS = Path(os.environ.get("BLUEPIXEL_ROMS", PIXEL / "web/roms"))
sys.path.insert(0, str(GLASNOST / "tools/glasnost"))

FRAMES = 1500
CONST = {k: int(v, 0) for k, v in re.findall(
    r"^([A-Z_]+) *= *(0x[0-9A-Fa-f]+|\d+)", (PROJECT / "common.inc").read_text(), re.M)}
WAYPOINTS = CONST["WP_COUNT"]
ASPHALT, CAR = CONST["ASPHALT_BYTE"], CONST["CAR_BYTE"]
CAR_W, CAR_H = CONST["CAR_W"], CONST["CAR_H"]
# Closest the car must get to a waypoint before heading for the next one.
TURN_LIMIT = 4


def asphalt(x, y):
    def inside(name):
        x0, y0, w, h = (CONST[f"{name}_{k}"] for k in "XYWH")
        return x0 <= x < x0 + w and y0 <= y < y0 + h
    return inside("TRACK") and not inside("INFIELD")


def screen_byte(x, y, car):
    if car[0] <= x < car[0] + CAR_W and car[1] <= y < car[1] + CAR_H:
        return CAR
    return ASPHALT if asphalt(x, y) else 0


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Circuit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            emu.load(PROJECT / "build/liftandcoast.dsk", PROJECT / "build/obj/liftandcoast.noi")
            emu.run(150)
            emu.call("input.text", {"text": 'run"liftandc\n'})
            emu.run(600)
            cls.trace = []
            for _ in range(FRAMES):
                emu.run(1)
                cls.trace.append((emu.read("car_x")[0], emu.read("car_y")[0],
                                  emu.read("wp_idx")[0]))
            # prev_x/prev_y: where the car is drawn (the logic is one step ahead).
            cls.car = tuple(emu.read("prev_x", 2))
            cls.wp = emu.read("wp_x", 2 * WAYPOINTS)   # wp_y follows wp_x
            cls.rgba = base64.b64decode(emu.capture()["data_base64"])
            cls.screen = [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]

    def test_laps_visit_every_waypoint_in_order(self):
        steps = [b for (*_, a), (*_, b) in zip(self.trace, self.trace[1:]) if a != b]
        self.assertGreaterEqual(len(steps), 3 * WAYPOINTS, f"only {len(steps)} waypoints: {steps}")
        for a, b in zip(steps, steps[1:]):
            self.assertEqual(b, (a + 1) % WAYPOINTS)

    def test_car_never_leaves_the_asphalt(self):
        for x, y, _ in self.trace:
            for cx, cy in ((x, y), (x + CAR_W - 1, y), (x, y + CAR_H - 1), (x + CAR_W - 1, y + CAR_H - 1)):
                self.assertTrue(asphalt(cx, cy), f"car at {x},{y}")

    def test_runs_at_50_updates_per_second(self):
        # Speed never falls to 0, so every frame moves the car.
        idle = sum(a[:2] == b[:2] for a, b in zip(self.trace, self.trace[1:]))
        self.assertEqual(idle, 0)

    def test_each_waypoint_is_reached_before_the_next(self):
        for (x, y, a), (*_, b) in zip(self.trace, self.trace[1:]):
            if a != b:
                dist = abs(self.wp[a] - x) + abs(self.wp[a + WAYPOINTS] - y)
                self.assertLessEqual(dist, TURN_LIMIT, f"waypoint {a} left from {x},{y}")

    def test_palette_shows_black_white_and_red(self):
        rgba = self.rgba
        colours = {tuple(rgba[i:i + 3]) for i in range(0, len(rgba), 4)}
        def hue(c):
            top = max(c)
            return tuple(v > 60 for v in c) if top > 60 else (False,) * 3
        seen = {hue(c) for c in colours}
        # palette.json: pen 0 black, pen 2 white (equal channels), pen 3 dark red
        self.assertIn((True, True, True), seen, colours)
        self.assertIn((True, False, False), seen, colours)
        self.assertIn((False, False, False), seen, colours)
        self.assertTrue(any(min(c) > 60 and max(c) - min(c) < 16 for c in colours), colours)

    def test_screen_is_track_plus_one_car_without_trails(self):
        bad = [(x, y, hex(row[x])) for y, row in enumerate(self.screen) for x in range(80)
               if row[x] != screen_byte(x, y, self.car)]
        self.assertEqual(bad[:5], [])


if __name__ == "__main__":
    unittest.main()
