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

FRAMES = int(os.environ.get("LAP_FRAMES", 2400))
CONST = {k: int(v, 0) for k, v in re.findall(
    r"^([A-Z_]+) *= *(0x[0-9A-Fa-f]+|\d+)", (PROJECT / "common.inc").read_text(), re.M)}
WAYPOINTS = CONST["WP_COUNT"]
ASPHALT = CONST["ASPHALT_BYTE"]
CAR_W, CAR_H = CONST["CAR_W"], CONST["CAR_H"]
# Closest the car must get to a waypoint before heading for the next one.
TURN_LIMIT = 4
CAPTURES = 700                                  # frames checked on screen, a whole lap
X_LINES = 4                                     # a byte is as wide as 4 lines are tall


def on_track(rects, x, y):
    return any(rx <= x < rx + w and ry <= y < ry + h for rx, ry, w, h in rects)


def screen_byte(rects, x, y, car, sprite):
    if car[0] <= x < car[0] + CAR_W and car[1] <= y < car[1] + CAR_H:
        return sprite[(y - car[1]) * CAR_W + x - car[0]]
    return ASPHALT if on_track(rects, x, y) else CONST["GRASS_BYTE"]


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
            cls.motion = []
            cls.frames = []                              # (drawn direction, body pixels on screen)
            for n in range(FRAMES):
                emu.run(1)
                cls.trace.append((emu.read("car_x")[0], emu.read("car_y")[0],
                                  emu.read("wp_idx")[0]))
                fx, x, fy, y = emu.read("car_x_frac", 4)
                cls.motion.append((x * 256 + fx, y * 256 + fy,
                                   emu.read("car_dir")[0], emu.read("car_speed")[0]))
                if n < CAPTURES:
                    rgba = base64.b64decode(emu.capture()["data_base64"])
                    pixels = zip(rgba[::4], rgba[1::4], rgba[2::4])
                    reds = sum(r > 200 and g < 60 and b < 60 for r, g, b in pixels)
                    cls.frames.append((emu.read("drawn_dir")[0], reds))
            # prev_x/prev_y: where the car is drawn (the logic is one step ahead).
            size = CAR_W * CAR_H
            cls.drawn_dir = emu.read("drawn_dir")[0]
            art = emu.read("game_car_sprites", 8 * size)
            cls.sprites = [art[i * size:(i + 1) * size] for i in range(8)]
            cls.car = tuple(emu.read("prev_x", 2))
            words = emu.read("vel_x", 32)               # vel_y follows vel_x
            words = [int.from_bytes(words[i:i + 2], "little", signed=True) for i in range(0, 32, 2)]
            cls.velocity = list(zip(words[:8], words[8:]))
            cls.rects = []
            table = emu.read("track_rects", 256)
            while table[0]:
                cls.rects.append(tuple(table[:4]))
                table = table[4:]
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
                self.assertTrue(on_track(self.rects, cx, cy), f"car at {x},{y}")

    def test_runs_at_50_updates_per_second(self):
        # Speed never falls to 0, so every frame moves the car.
        idle = sum(a[:2] == b[:2] for a, b in zip(self.motion, self.motion[1:]))
        self.assertEqual(idle, 0)

    def test_each_waypoint_is_reached_before_the_next(self):
        for (x, y, a), (*_, b) in zip(self.trace, self.trace[1:]):
            if a != b:
                dist = X_LINES * abs(self.wp[a] - x) + abs(self.wp[a + WAYPOINTS] - y)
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

    def test_visual_speed_is_the_same_in_the_eight_directions(self):
        speeds = [((X_LINES * x) ** 2 + y ** 2) ** 0.5 for x, y in self.velocity]
        self.assertLessEqual(max(speeds) / min(speeds), 1.02, speeds)
        signs = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]
        self.assertEqual([((x > 0) - (x < 0), (y > 0) - (y < 0)) for x, y in self.velocity], signs)

    def test_car_moves_by_the_velocity_table(self):
        speeds = set()
        for (x0, y0, *_), (x, y, d, speed) in zip(self.motion, self.motion[1:]):
            vx, vy = self.velocity[d]
            self.assertEqual((x - x0, y - y0), (vx * speed, vy * speed))
            speeds.add(speed)
        self.assertLess(min(speeds), max(speeds), "the car never lifts")
        self.assertEqual((min(speeds), max(speeds)), (CONST["MIN_SPEED"], CONST["MAX_SPEED"]))

    def test_sprite_follows_direction_and_never_flickers(self):
        # Pixels of the body pen (4: bits 5 and 4) on the raster the beam really
        # showed: a car caught half erased would show fewer.
        body = [sum((b & 0xAA) == 0x20 for b in s) + sum((b & 0x55) == 0x10 for b in s)
                for s in self.sprites]
        self.assertEqual(len(set(self.sprites)), 8)
        self.assertTrue(all(body), body)
        scale = max(r for _, r in self.frames) / max(body[d] for d, _ in self.frames)
        for (before, _), (now, reds) in zip(self.frames, self.frames[1:]):
            self.assertIn(reds / scale, (body[before], body[now]))
        self.assertTrue({0, 2, 4, 6} <= {d for d, _ in self.frames})

    def test_car_lifts_only_for_corners(self):
        # Speed may drop only with a corner of the lap ahead (x and y of the
        # neighbouring waypoints both change), never in the middle of a straight.
        wx, wy = self.wp[:WAYPOINTS], self.wp[WAYPOINTS:]
        lifts = {wp for (*_, s0), (*_, s1), (*_, wp) in
                 zip(self.motion, self.motion[1:], self.trace[1:]) if s1 < s0}
        self.assertTrue(lifts)
        for i in lifts:
            before, after = i - 1, (i + 1) % WAYPOINTS
            self.assertTrue(wx[before] != wx[after] and wy[before] != wy[after],
                            f"lifts at waypoint {i}, on a straight")

    def test_screen_is_track_plus_one_car_without_trails(self):
        bad = [(x, y, hex(row[x])) for y, row in enumerate(self.screen) for x in range(80)
               if row[x] != screen_byte(self.rects, x, y, self.car, self.sprites[self.drawn_dir])]
        self.assertEqual(bad[:5], [])


if __name__ == "__main__":
    unittest.main()
