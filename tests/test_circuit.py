"""Plays the built game in BluePixel headless and checks a whole lap of the circuit.

    ../../bin/glasnost build && python3 -m unittest discover -s tests -v

Skipped when the emulator is missing. Environment (optional): GLASNOST_ROOT,
BLUEPIXEL_HEADLESS, BLUEPIXEL_ROMS.
"""
import base64
import os
import random
import re
import sys
import unittest
from collections import Counter
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
GLASNOST = Path(os.environ.get("GLASNOST_ROOT", PROJECT.parents[1])).resolve()
PIXEL = GLASNOST.parent / "BluePixel"
HEADLESS = Path(os.environ.get("BLUEPIXEL_HEADLESS", PIXEL / "build/bluepixel-headless"))
ROMS = Path(os.environ.get("BLUEPIXEL_ROMS", PIXEL / "web/roms"))
sys.path.insert(0, str(GLASNOST / "tools/glasnost"))

FRAMES = int(os.environ.get("LAP_FRAMES", 4000))
CAPTURES = 1000                                 # frames checked on screen, over a lap
CONST = {k: int(v, 0) for k, v in re.findall(
    r"^([A-Z_]+) *= *(0x[0-9A-Fa-f]+|\d+)", (PROJECT / "common.inc").read_text(), re.M)}
WAYPOINTS, CARS, SIZE = CONST["WP_COUNT"], CONST["CAR_COUNT"], CONST["CAR_SIZE"]
ASPHALT, GRASS = CONST["ASPHALT_BYTE"], CONST["GRASS_BYTE"]
W, H = CONST["CAR_W"], CONST["CAR_H"]
X_LINES = 4               # a byte is as wide as 4 lines are tall
BODY_PENS = (4, 12, 10, 6)                      # TEAMS in scripts/gen_car.py
BODY_RGB = ((255, 0, 0), (0, 0, 255), (0, 255, 255), (255, 255, 0))


class Car:
    """One record of the table cars."""
    def __init__(self, raw):
        for name in ("X", "Y", "DIR", "SPEED", "MAX", "WP", "DIST", "PREV_X", "PREV_Y", "DRAWN_DIR", "LANE", "SHIFT", "TOP", "FROM", "TURN", "LIFT", "EXIT"):
            setattr(self, {"FROM": "frm"}.get(name, name.lower()), raw[CONST["CAR_" + name]])
        self.fx = self.x * 256 + raw[CONST["CAR_X_FRAC"]]
        self.fy = self.y * 256 + raw[CONST["CAR_Y_FRAC"]]


def mode0_pens(byte):
    def pen(b):
        return (b >> 7 & 1) | (b >> 3 & 1) << 1 | (b >> 5 & 1) << 2 | (b >> 1 & 1) << 3
    return pen(byte), pen(byte << 1 & 0xFF)


# Rounded corners: vertex and side of the arc's centre (right, below).
RADIUS = 24               # lines
# Outer ones are grass beyond the arc; inner ones, asphalt.
OUTER = [(1, 2, 1, 1), (36, 2, 0, 1), (23, 122, 1, 0), (57, 122, 0, 0), (44, 2, 1, 1), (79, 2, 0, 1),
         (79, 198, 0, 0), (1, 198, 1, 0)]
INNER = [(14, 46, 1, 1), (23, 46, 0, 1), (36, 78, 1, 0), (44, 78, 0, 0), (57, 46, 1, 1), (66, 46, 0, 1),
         (66, 154, 0, 0), (14, 154, 1, 0)]


def ground(rects):
    """200 rows of 160 booleans: the pixel is asphalt."""
    rows = [[any(x <= px // 2 < x + w and y <= py < y + h for x, y, w, h in rects)
             for px in range(160)] for py in range(200)]
    for corners, width, asphalt in ((OUTER, 12, False), (INNER, 8, True)):
        for x, y, right, below in corners:
            for i in range(width):
                for j in range(RADIUS):
                    if (RADIUS - 2 * i - 1) ** 2 + (RADIUS - j - .5) ** 2 > RADIUS ** 2:
                        rows[y + j if below else y - 1 - j][2 * x + i if right else 2 * x - 1 - i] = asphalt
    return rows


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Circuit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            emu.load(PROJECT / "build/liftandcoast.dsk", PROJECT / "build/obj/liftandcoast.noi")
            emu.run(150)
            emu.call("input.text", {"text": 'run"liftandc\n'})
            for _ in range(1500):                   # until the cars move
                emu.run(1)
                record = emu.read("cars", 4)        # the first car has left its place
                if record[1] == 67 and 90 < record[3] < 100:
                    break
            else:
                raise RuntimeError("the game did not start")
            emu.run(5)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            cls.trace, cls.raster = [], []
            for n in range(FRAMES):
                emu.run(1)
                cls.trace.append(cars())
                if n < CAPTURES:
                    rgba = base64.b64decode(emu.capture()["data_base64"])
                    counts = Counter(memoryview(rgba).cast("I").tolist())
                    cls.raster.append([counts[int.from_bytes(bytes(c) + b"\xff", "little")]
                                       for c in BODY_RGB])
            cls.colours = set(counts)
            art = emu.read("game_car_sprites", CARS * 16 * W * H)
            cls.sprites = [[art[(c * 16 + d) * W * H:(c * 16 + d + 1) * W * H] for d in range(16)]
                           for c in range(CARS)]
            cls.rects, table = [], emu.read("track_rects", 256)
            while table[0]:
                cls.rects.append(tuple(table[:4]))
                table = table[4:]
            cls.ground = ground(cls.rects)
            words = emu.read("vel_x", 64)               # vel_y follows vel_x
            words = [int.from_bytes(words[i:i + 2], "little", signed=True) for i in range(0, 64, 2)]
            cls.velocity = list(zip(words[:16], words[16:]))
            wp = emu.read("wp_x", 6 * WAYPOINTS)        # three lanes; wp_y follows wp_x
            cls.wp = list(zip(wp[:3 * WAYPOINTS], wp[3 * WAYPOINTS:]))
            cls.wp_dir = emu.read("wp_dir", WAYPOINTS)
            cls.corner_speed = emu.read("corner_speed", WAYPOINTS)
            cls.screen = [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            cls.last = cars()
            saved = emu.save()
            address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)",
                                    (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            def poke(car, **fields):
                for name, value in fields.items():
                    emu.write(address + car * SIZE + CONST["CAR_" + name], value)
            # Random base speeds: overlaps and asphalt exits, checked by one test.
            rng, cls.random_runs = random.Random(1), []
            grids = [[6, 2, 6, 2]] + [[rng.randint(2, 6) for _ in range(CARS)] for _ in range(4)]
            for tops in grids:
                emu.restore(saved)
                for c, top in enumerate(tops):
                    poke(c, MAX=top)
                run = []
                for _ in range(1500):
                    emu.run(1)
                    run.append(cars())
                cls.random_runs.append((tops, run))
            # Worst case for the beam: three abreast on the top straight, and one behind.
            emu.restore(saved)
            for car in cars():                          # wipe the drawings left behind
                for y in range(car.prev_y, car.prev_y + H):
                    for x in range(car.prev_x, car.prev_x + W):
                        emu.write(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80 + x, ASPHALT)
            for c, (x, lane) in enumerate(((58, 0), (58, 1), (58, 2), (44, 1))):
                y = cls.wp[5 + lane * WAYPOINTS][1]
                poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=4, DRAWN_DIR=4, TURN=0, WP=5, LANE=lane * WAYPOINTS,
                     SHIFT=0, SPEED=3, MAX=3)
            cls.abreast = []
            for _ in range(12):
                emu.run(1)
                rgba = base64.b64decode(emu.capture()["data_base64"])
                counts = Counter(memoryview(rgba).cast("I").tolist())
                cls.abreast.append((cars(), [counts[int.from_bytes(bytes(c) + b"\xff", "little")]
                                             for c in BODY_RGB]))

    def test_track_rectangles_fit_the_screen_and_three_cars(self):
        for x, y, w, h in self.rects:
            self.assertTrue(w <= 64 and x + w <= 80 and y + h <= 200, (x, y, w, h))
            self.assertTrue(w >= 3 * W and h >= 3 * H, (x, y, w, h))
        self.assertEqual(len(self.rects), 9)

    def each(self):
        for c in range(CARS):
            yield c, [frame[c] for frame in self.trace]

    def on_track(self, x, y):
        """The whole box of a car at x, y is asphalt."""
        return all(all(self.ground[cy][2 * x:2 * (x + W)]) for cy in range(y, y + H))

    def test_laps_visit_every_waypoint_in_order(self):
        for c, t in self.each():
            steps = [b.wp for a, b in zip(t, t[1:]) if a.wp != b.wp]
            self.assertGreaterEqual(len(steps), 2 * WAYPOINTS, f"car {c}: {steps}")
            for a, b in zip(steps, steps[1:]):
                self.assertEqual(b, (a + 1) % WAYPOINTS, f"car {c}")

    def test_cars_never_leave_the_asphalt(self):
        for c, t in self.each():
            for x, y in {(s.x, s.y) for s in t}:
                self.assertTrue(self.on_track(x, y), f"car {c} at {x},{y}")

    def test_cars_never_overlap(self):
        for n, frame in enumerate(self.trace):
            for i, a in enumerate(frame):
                for j, b in enumerate(frame[:i]):
                    self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H,
                                     f"frame {n}: cars {j} and {i} at {a.x},{a.y}")

    def test_cars_overtake_each_other_again_and_again(self):
        # A pass is a change of order on the road that lasts 50 frames between cars
        # less than 2 corners apart.
        key, lap = [], [0] * CARS
        for k, f in enumerate(self.trace):
            for c in range(CARS):
                lap[c] += (f[c].wp - self.trace[k - 1][c].wp) % WAYPOINTS if k else f[c].wp
            key.append([lap[c] * 1000 - f[c].dist for c in range(CARS)])
        passed, full = [0] * CARS, WAYPOINTS * 1000
        for i in range(CARS):
            for j in range(i):
                order, pending = None, 0
                for k in key:
                    ahead = (k[i] - k[j]) % full
                    now = 0 < ahead < full // 2
                    pending = pending + 1 if now != order else 0
                    if pending > 50:
                        if order is not None and min(ahead, full - ahead) < 2000:
                            passed[i if now else j] += 1
                        order = now
        self.assertGreaterEqual(sum(passed), 10, passed)
        self.assertTrue(all(passed), passed)

    def test_lanes_run_from_right_to_left_of_travel(self):
        sides = {0: (-1, 0), 4: (0, -1), 8: (1, 0), 12: (0, 1)}      # towards the left
        for i, d in enumerate(self.wp_dir):
            for lane in (0, 1):      # right to middle, middle to left
                (x0, y0), (x1, y1) = (self.wp[i + WAYPOINTS * k] for k in (lane, lane + 1))
                sx, sy = sides[d]
                self.assertGreaterEqual((x1 - x0) * sx, W + 1 if sx else 0, f"waypoint {i}")
                self.assertGreaterEqual((y1 - y0) * sy, H + 2 if sy else 0, f"waypoint {i}")

    def test_a_car_is_marked_while_it_changes_lane(self):
        for c, t in self.each():
            for n, (a, b) in enumerate(zip(t, t[1:])):
                if a.lane == b.lane:
                    continue
                self.assertEqual(b.shift, 1, f"car {c} frame {n}")
                end = next((k for k in range(n + 1, len(t)) if not t[k].shift), None)
                if end is None:
                    continue                        # the trace ends during the change
                wx, wy = self.wp[b.wp + b.lane]
                off = abs(wx - t[end].x) if self.wp_dir[b.wp] in (0, 8) else abs(wy - t[end].y) // 2
                self.assertEqual(off, 0, f"car {c} frame {n}: mark dropped off its lane")

    def test_lane_changes_start_on_a_long_straight(self):
        for c, t in self.each():
            for a, b in zip(t, t[1:]):
                if a.lane != b.lane:
                    self.assertGreaterEqual(b.dist, CONST["PASS_DIST"], f"car {c}")
                    self.assertGreaterEqual(b.frm - b.dist, 24, f"car {c}")

    def test_speed_does_not_stutter(self):
        # Outside corners, at most one dip of the speed per straight.
        for c, t in self.each():
            dips, down = 0, False
            for a, b in zip(t, t[1:]):
                if a.speed > b.speed and not down:
                    dips, down = dips + 1, True
                elif b.speed > a.speed:
                    down = False
            corners = sum(a.wp != b.wp for a, b in zip(t, t[1:]))
            self.assertLessEqual(dips, 2 * corners + 2, f"car {c}")

    def test_random_top_speeds_never_overlap_nor_leave_the_asphalt(self):
        for tops, run in self.random_runs:
            for n, frame in enumerate(run):
                for i, a in enumerate(frame):
                    for b in frame[:i]:
                        self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"{tops} frame {n}")
                    self.assertTrue(CONST["MIN_SPEED"] <= a.speed <= 8, f"{tops} frame {n}")
                    self.assertTrue(self.on_track(a.x, a.y), f"{tops} frame {n}: {a.x},{a.y}")

    def test_four_cars_on_the_top_straight_beat_the_beam(self):
        for n, (frame, reds) in enumerate(self.abreast[2:]):
            for c, car in enumerate(frame):
                body = sum(mode0_pens(b).count(BODY_PENS[c]) for b in self.sprites[c][car.drawn_dir])
                scale = max(r[c] for r in self.raster) / max(
                    sum(mode0_pens(b).count(BODY_PENS[c]) for b in s) for s in self.sprites[c])
                self.assertEqual(reds[c], body * scale, f"frame {n} car {c}")

    def test_runs_at_50_updates_per_second(self):
        for c, t in self.each():
            idle = sum((a.fx, a.fy) == (b.fx, b.fy) for a, b in zip(t, t[1:]))
            self.assertEqual(idle, 0, f"car {c}")

    def test_each_corner_is_reached_in_its_lane(self):
        for c, t in self.each():
            for a, b in zip(t, t[1:]):
                if a.wp != b.wp:
                    wx, wy = self.wp[a.wp + a.lane]
                    along, across = X_LINES * abs(wx - a.x), abs(wy - a.y)
                    if self.wp_dir[a.wp] in (0, 8):
                        along, across = across, along
                    self.assertTrue(along <= 25 + X_LINES and across <= X_LINES,
                                    f"car {c} waypoint {a.wp} from {a.x},{a.y}")

    def test_corners_are_wide_arcs_at_corner_speed(self):
        # The heading goes from one straight to the next over 20 lines along each.
        for c, t in self.each():
            for n in range(1, len(t) - 80):
                if t[n].wp == t[n - 1].wp:
                    continue
                old, new = self.wp_dir[t[n - 1].wp], self.wp_dir[t[n].wp]
                done = next(k for k in range(n, n + 60) if t[k].dir == new)
                end, start = t[done - 1], t[n - 1]
                for side in (X_LINES * abs(end.fx - start.fx), abs(end.fy - start.fy)):
                    self.assertTrue(20 <= side / 256 <= 24.5, f"car {c} frame {n}: {side / 256}")
                self.assertFalse(t[n].shift, f"car {c} frame {n} turns while changing lane")
                after = [s for s in t[done:done + 12] if s.lane == t[done].lane and s.wp == t[done].wp]
                self.assertTrue(all(s.dir == new for s in after), f"car {c} frame {n} wiggles")
                turned = [t[k].dir for k in range(n, done + 1)]
                step = 1 if (new - old) % 16 == 4 else -1
                self.assertEqual(sorted(set((d - old) * step % 16 for d in turned)), [1, 2, 3, 4], f"car {c} frame {n}")
                self.assertTrue(all(t[k].speed <= self.corner_speed[t[n - 1].wp] for k in range(n, done)), f"car {c} frame {n}")

    def test_corners_are_fast_and_slow(self):
        self.assertGreaterEqual(len(set(self.corner_speed)), 3)
        self.assertTrue(all(CONST["MIN_SPEED"] <= v <= 5 for v in self.corner_speed), self.corner_speed)
        seen = {}                                   # fastest arc in each corner
        for c, t in self.each():
            for a, b in zip(t, t[1:]):
                if a.wp != b.wp:
                    seen[a.wp] = max(seen.get(a.wp, 0), b.speed)
        self.assertEqual([seen[i] for i in range(WAYPOINTS)], list(self.corner_speed))

    def test_cars_do_not_accelerate_in_the_arc(self):
        for c, t in self.each():
            for n, (a, b) in enumerate(zip(t, t[1:])):
                if a.turn and b.turn:
                    self.assertLessEqual(b.speed, a.speed, f"car {c} frame {n}")

    def test_characters_trade_braking_for_exit(self):
        # Latest brakers get away slower: they accelerate one frame in EXIT + 1.
        traits = {(t[0].lift, t[0].exit) for c, t in self.each()}
        self.assertGreaterEqual(len(traits), 2)
        for c, t in self.each():
            ups = [n for n, (a, b) in enumerate(zip(t, t[1:])) if b.speed > a.speed]
            self.assertGreater(len(ups), 20)
            self.assertEqual(len({n % (t[0].exit + 1) for n in ups}), 1, f"car {c}")
            lifts = [a.dist for a, b in zip(t, t[1:]) if b.speed < a.speed and not b.turn and a.wp == b.wp
                     and b.speed >= self.corner_speed[b.wp]
                     and CONST["LIFT_DIST"] <= b.dist < CONST["LIFT_DIST"] + 8]
            if t[0].exit == 0:
                self.assertGreater(len(lifts), 20, f"car {c} never lifts early")

    def test_visual_speed_is_the_same_in_the_sixteen_headings(self):
        speeds = [((X_LINES * x) ** 2 + y ** 2) ** 0.5 for x, y in self.velocity]
        self.assertLessEqual(max(speeds) / min(speeds), 1.02, speeds)
        signs = [(0, -1)] + [(1, -1)] * 3 + [(1, 0)] + [(1, 1)] * 3 + [(0, 1)] + \
            [(-1, 1)] * 3 + [(-1, 0)] + [(-1, -1)] * 3
        self.assertEqual([((x > 0) - (x < 0), (y > 0) - (y < 0)) for x, y in self.velocity], signs)

    def test_cars_move_by_the_velocity_table(self):
        for c, t in self.each():
            for a, b in zip(t, t[1:]):
                vx, vy = self.velocity[b.dir]
                self.assertEqual((b.fx - a.fx, b.fy - a.fy), (vx * b.speed, vy * b.speed), f"car {c}")
                self.assertTrue(CONST["MIN_SPEED"] <= b.speed <= max(a.speed, b.top))

    def test_cars_with_nobody_near_lift_only_for_corners(self):
        for k, (f, g) in enumerate(zip(self.trace, self.trace[1:])):
            for c, (a, b) in enumerate(zip(f, g)):
                alone = all(X_LINES * abs(o.x - b.x) + abs(o.y - b.y) > 160
                            for n, o in enumerate(g) if n != c)
                if alone and b.speed < a.speed and a.speed <= b.top:
                    self.assertLess(b.dist, CONST["LIFT_DIST"] + b.lift, f"frame {k} car {c}")
        for a, b in zip(self.wp_dir, self.wp_dir[1:]):
            self.assertIn((b - a) % 16, (4, 12), "a waypoint is on a straight")

    def test_palette_shows_the_four_teams_on_grey(self):
        seen = {c.to_bytes(4, "little")[:3] for c in self.colours}
        for rgb in (*BODY_RGB, (0, 0, 0), (128, 128, 128), (255, 255, 255)):
            self.assertIn(bytes(rgb), seen)

    def test_raster_never_shows_a_car_missing(self):
        # Body pixels the beam really showed, against those of the drawn sprite. A car
        # drawn while the beam crosses it would show fewer.
        for c in range(CARS):
            body = [sum(mode0_pens(b).count(BODY_PENS[c]) for b in s) for s in self.sprites[c]]
            self.assertEqual(len(set(self.sprites[c])), 16)
            self.assertTrue(all(body), body)
            scale = max(r[c] for r in self.raster) / max(
                body[f[c].drawn_dir] for f in self.trace[:CAPTURES])
            for n in range(1, CAPTURES):
                allowed = {body[self.trace[k][c].drawn_dir] for k in (n - 1, n)}
                self.assertIn(self.raster[n][c] / scale, allowed, f"frame {n} car {c}")

    def test_screen_is_track_plus_cars_without_trails(self):
        bad = []
        for y, row in enumerate(self.screen):
            for x in range(80):
                left, right = self.ground[y][2 * x:2 * x + 2]
                want = (ASPHALT & 0xAA if left else GRASS) | (ASPHALT & 0x55 if right else GRASS)
                for car, art in zip(self.last, self.sprites):
                    if 0 <= x - car.prev_x < W and 0 <= y - car.prev_y < H:
                        want = art[car.drawn_dir][(y - car.prev_y) * W + x - car.prev_x]
                if row[x] != want:
                    bad.append((x, y, hex(row[x])))
        self.assertEqual(bad[:5], [])


if __name__ == "__main__":
    unittest.main()
