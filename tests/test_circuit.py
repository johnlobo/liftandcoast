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
    r"^([A-Z_0-9]+) *= *(0x[0-9A-Fa-f]+|\d+)", (PROJECT / "common.inc").read_text(), re.M)}
WAYPOINTS, CARS, SIZE = CONST["WP_COUNT"], CONST["CAR_COUNT"], CONST["CAR_SIZE"]
ASPHALT, GRASS = CONST["ASPHALT_BYTE"], CONST["GRASS_BYTE"]
W, H = CONST["CAR_W"], CONST["CAR_H"]
X_LINES = 4               # a byte is as wide as 4 lines are tall
BODY_PENS = (4, 12, 10, 6)                      # TEAMS in scripts/gen_car.py
BODY_RGB = ((255, 0, 0), (0, 0, 255), (0, 255, 255), (255, 255, 0))


class Car:
    """One record of the table cars."""
    def __init__(self, raw):
        for name in ("X", "Y", "DIR", "SPEED", "MAX", "WP", "DIST", "PREV_X", "PREV_Y", "DRAWN_DIR", "LANE", "SHIFT", "TOP", "FROM", "TURN", "LIFT", "EXIT", "LAP", "PLACE"):
            setattr(self, {"FROM": "frm"}.get(name, name.lower()), raw[CONST["CAR_" + name]])
        self.fuel = raw[CONST["CAR_FUEL"]] | raw[CONST["CAR_FUEL"] + 1] << 8
        self.slip = raw[CONST["CAR_SLIP"]]
        self.fx = self.x * 256 + raw[CONST["CAR_X_FRAC"]]
        self.fy = self.y * 256 + raw[CONST["CAR_Y_FRAC"]]


def crosses(before, after):
    """The car crosses the finish line, to the west on the bottom straight."""
    return after.wp == WAYPOINTS - 1 and before.x > CONST["LINE_X"] >= after.x


def body_pixels(emu):
    """Pixels of each body colour on the monitor, without the HUD, which repeats them."""
    shot = emu.capture()
    rgba = memoryview(base64.b64decode(shot["data_base64"])).cast("I")
    x0, y0 = 64 + 8 * CONST["HUD_X"], 35 + CONST["HUD_TITLE_Y"]
    x1, y1 = x0 + 8 * CARS * CONST["HUD_CELL_W"], 35 + CONST["HUD_BAR_Y"] + CONST["HUD_BAR_H"]
    counts = Counter()
    for y in range(shot["height"]):
        row = rgba[y * shot["width"]:(y + 1) * shot["width"]].tolist()
        counts.update(row[:x0] + row[x1:] if y0 <= y < y1 else row)
    return counts, [counts[int.from_bytes(bytes(c) + b"\xff", "little")] for c in BODY_RGB]


def mode0_pens(byte):
    def pen(b):
        return (b >> 7 & 1) | (b >> 3 & 1) << 1 | (b >> 5 & 1) << 2 | (b >> 1 & 1) << 3
    return pen(byte), pen(byte << 1 & 0xFF)


# Rounded corners: vertex and side of the arc's centre (right, below).
RADIUS = 20               # of the outer ones, in lines
RIM = [26, 21, 16, 12, 9, 7, 5, 4, 2, 1]        # lines of asphalt over the columns of the inner ones
OUTER = [(2, 2, 1, 1), (35, 2, 0, 1), (24, 122, 1, 0), (56, 122, 0, 0), (45, 2, 1, 1), (78, 2, 0, 1),
         (78, 198, 0, 0), (2, 198, 1, 0)]
INNER = [(13, 46, 1, 1), (24, 46, 0, 1), (35, 78, 1, 0), (45, 78, 0, 0), (56, 46, 1, 1), (67, 46, 0, 1),
         (67, 154, 0, 0), (13, 154, 1, 0)]


def ground(rects):
    """200 rows of 160 booleans: the pixel is asphalt."""
    rows = [[any(x <= px // 2 < x + w and y <= py < y + h for x, y, w, h in rects)
             for px in range(160)] for py in range(200)]
    for x, y, right, below in OUTER:
        for i in range(RADIUS // 2):
            for j in range(RADIUS):
                if (RADIUS - 2 * i - 1) ** 2 + (RADIUS - j - .5) ** 2 > RADIUS ** 2:
                    rows[y + j if below else y - 1 - j][2 * x + i if right else 2 * x - 1 - i] = False
    for x, y, right, below in INNER:
        for i, height in enumerate(RIM):
            for j in range(height):
                rows[y + j if below else y - 1 - j][2 * x + i if right else 2 * x - 1 - i] = True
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
            for _ in range(1500):                   # until it waits for a key
                emu.run(1)
                if emu.read("waiting", 1)[0] == CONST["WAIT_PRESS"] and emu.read("cars", 2)[1] == CONST["LINE_X"] + 1:
                    break
            else:
                raise RuntimeError("the game did not start")
            emu.run(60)
            def screen():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            grid = emu.read("cars", CARS * SIZE)
            emu.run(100)
            cls.grid = (grid, emu.read("cars", CARS * SIZE), emu.read("hud_drawn", CARS + 1)[CARS], screen())
            cls.grid_state = emu.save()
            emu.key(5, 0x80, True)                  # space
            emu.run(3)
            emu.key(5, 0x80, False)
            cls.started = emu.read("waiting", 1)[0]
            if cls.started:
                raise RuntimeError("the race did not start with the key")
            start = emu.save()
            emu.write("race_laps", 255)             # no end of race except in its own test
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            cls.trace, cls.raster = [], []
            for n in range(FRAMES):
                emu.run(1)
                cls.trace.append(cars())
                if n < CAPTURES:
                    counts, reds = body_pixels(emu)
                    cls.raster.append(reds)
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
            noi = (PROJECT / "build/obj/liftandcoast.noi").read_text()
            addresses = {n: int(a, 16) for n, a in re.findall(r"^DEF (\S+) (0x[0-9A-Fa-f]+)", noi, re.M)}
            address = addresses["cars"]
            def poke(car, **fields):
                for name, value in fields.items():
                    emu.write(address + car * SIZE + CONST["CAR_" + name], value)
            # A whole race of 2 laps, its result and the start of the next one.
            emu.restore(start)
            emu.write("race_laps", 2)
            cls.race, cls.race_screens = [], {}
            while len(cls.race) < 4000:
                emu.run(1)
                cls.race.append((cars(), list(emu.read("order", CARS)), emu.read("finished", 1)[0],
                                 list(emu.read("hud_drawn", CARS + 1))))
                done = cls.race[-1][2]
                if done == CARS and "result" not in cls.race_screens and len([r for r in cls.race if r[2] == CARS]) == 60:
                    cls.race_screens["result"] = (screen(), cls.race[-1][0], cls.race[-1][1])
                if not done and len(cls.race) > 1 and any(r[2] == CARS for r in cls.race[-60:]) and cls.race[-30][2] == 0:
                    break
            cls.race_screens["next"] = (screen(), cars(), list(emu.read("order", CARS)))
            emu.restore(cls.grid_state)             # a key held from before the grid
            emu.key(5, 0x80, True)
            emu.run(10)
            emu.write("waiting", CONST["WAIT_RELEASE"])
            cls.held = []
            for pressed in (None, False, True):
                if pressed is not None:
                    emu.key(5, 0x80, pressed)
                emu.run(20)
                cls.held.append(emu.read("waiting", 1)[0])
            emu.key(5, 0x80, False)
            # A whole race with its fuel.
            emu.restore(start)
            cls.fuel_race, cls.bars = [], None
            while len(cls.fuel_race) < 7000:
                emu.run(1)
                cls.fuel_race.append(cars())
                if len(cls.fuel_race) == 2000:      # half way: the bars on the screen
                    cls.bars = (cars(), list(emu.read("order", CARS)), screen())
                if len(cls.fuel_race) > 3000 and emu.read("finished", 1)[0] == CARS:
                    break
            cls.burn = emu.read("burn_rate", 9)
            # The same start lifting early or not.
            cls.lifted = {}
            for lift in (0, CONST["LIFT_MAX"]):
                emu.restore(start)
                poke(0, LIFT=lift)
                run = []
                for _ in range(380):
                    emu.run(1)
                    run.append(cars()[0])
                cls.lifted[lift] = (run[0].fuel - run[-1].fuel) / sum(c.speed for c in run)
            # Bars at every level.
            emu.restore(start)
            for c, fuel in enumerate((0, 10 * 256, 400, 92 * 256)):
                poke(c, LAP=2 * (CARS - c))         # the order stays: a swap reaches the bars later
                emu.write(address + c * SIZE + CONST["CAR_FUEL"], fuel & 255)
                emu.write(address + c * SIZE + CONST["CAR_FUEL"] + 1, fuel >> 8)
            emu.run(25)
            emu.write(address + 2 * SIZE + CONST["CAR_FUEL"], 200)        # the last drops, for a few frames
            emu.write(address + 2 * SIZE + CONST["CAR_FUEL"] + 1, 0)
            emu.run(12)
            cls.levels = (cars(), list(emu.read("order", CARS)), screen())
            # An empty tank: one car crawls.
            emu.restore(start)
            poke(2, FUEL=0)
            emu.write(address + 2 * SIZE + CONST["CAR_FUEL"] + 1, 0)
            cls.empty = []
            for _ in range(600):
                emu.run(1)
                cls.empty.append(cars())
            # Decision of the lap: the fuel left, the laps to go and what the last one used.
            cls.plans = []
            for lap, fuel, used, lift in ((5, 9000, 2000, 8), (5, 12000, 2000, 8), (5, 10100, 2000, 8), (8, 4000, 2500, 40),
                                          (5, 12000, 2000, 0), (9, 2500, 2400, 8)):
                emu.restore(start)
                poke(0, X=CONST["LINE_X"] + 1, Y=156, PREV_X=CONST["LINE_X"] + 1, PREV_Y=156, X_FRAC=0, WP=7, LANE=0, TURN=0,
                     DIR=12, DRAWN_DIR=12, LAP=lap - 1, PLACE=0, SPEED=4, LIFT=lift)
                for name, value in (("FUEL", fuel), ("LAP_FUEL", fuel + used)):
                    emu.write(address + CONST["CAR_" + name], value & 255)
                    emu.write(address + CONST["CAR_" + name] + 1, value >> 8)
                emu.run(6)
                cls.plans.append((lap, cars()[0].lap, cars()[0].lift))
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
            # Four cars on one straight, listed in reverse: by distance, and by place.
            cls.sorted_orders = []
            for places in ((0, 0, 0, 0), (1, 2, 3, 4), (0, 4, 0, 1)):
                emu.restore(saved)
                for c, (x, lane) in enumerate(((60, 2), (55, 0), (50, 1), (45, 0))):
                    y = cls.wp[5 + lane * WAYPOINTS][1]
                    poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=4, DRAWN_DIR=4, TURN=0, WP=5, LANE=lane * WAYPOINTS,
                         SHIFT=0, SPEED=2, MAX=2, LAP=1, PLACE=places[c], X_FRAC=0, Y_FRAC=0, FORM=0, SLIP=0)
                for place in range(CARS):
                    emu.write(addresses["order"] + place, CARS - 1 - place)
                emu.run(12)
                cls.sorted_orders.append(list(emu.read("order", CARS)))
            # The straight of the line: an outer car far from its corner, behind an inner one.
            emu.restore(saved)
            for c, (x, lane) in enumerate(((50, 1), (67, 0), (73, 2), (20, 1))):
                y = cls.wp[7 + lane * WAYPOINTS][1]
                poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=12, DRAWN_DIR=12, TURN=0, WP=7, LANE=lane * WAYPOINTS,
                     SHIFT=0, SPEED=2, MAX=2, LAP=1, PLACE=0, X_FRAC=0, Y_FRAC=0, FORM=0, SLIP=0)
            for place, c in enumerate((3, 0, 1, 2)):
                emu.write(addresses["order"] + place, c)
            cls.line_orders = []
            for _ in range(12):
                emu.run(1)
                cls.line_orders.append(list(emu.read("order", CARS)))
            # Finishes of fast cars behind slow ones.
            cls.finishes = []
            for tops in ((2, 5, 2, 5), (2, 2, 6, 2)):
                emu.restore(start)
                emu.write("race_laps", 2)
                for c, top in enumerate(tops):
                    poke(c, MAX=top)
                run = []
                while len(run) < 2500 and not (len(run) > 100 and all(c.place for c in run[-100])):
                    emu.run(1)
                    run.append(cars())
                cls.finishes.append((tops, run))
            # A slow car past the line, and fast ones behind it in its lane that finish too.
            emu.restore(start)
            emu.write("race_laps", 1)
            emu.write("finished", 1)
            for c, (x, place, speed) in enumerate(((39, 1, 2), (43, 0, 6), (48, 0, 6), (53, 0, 6))):
                poke(c, X=x, Y=156, PREV_X=x, PREV_Y=156, X_FRAC=0, Y_FRAC=0, DIR=12, DRAWN_DIR=12, TURN=0, WP=7, LANE=0,
                     SHIFT=0, SPEED=speed, MAX=max(2, speed), LAP=1, PLACE=place, FORM=0, SLIP=0)
            run = []
            for _ in range(200):
                emu.run(1)
                run.append(cars())
            cls.finishes.append(("queue", run))
            # Two slow cars: the leader laps them and the flag ends their race too.
            emu.restore(start)
            emu.write("race_laps", 4)
            for c in (1, 3):
                poke(c, MAX=2)
            poke(0, MAX=6), poke(2, MAX=6)
            for _ in range(6000):
                emu.run(10)
                if emu.read("finished", 1)[0] == CARS:
                    break
            cls.lapped = cars()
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
                cls.abreast.append((cars(), body_pixels(emu)[1]))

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
            for a, b, after in zip(t, t[1:], t[2:]):
                if a.lane != b.lane:
                    self.assertGreaterEqual(b.dist, CONST["PASS_DIST"], f"car {c}")
                    self.assertGreaterEqual(after.dist, CONST["PASS_DIST"] - 5, f"car {c}: in the new lane")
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
                    self.assertFalse(a.turn and a.shift, f"{tops} frame {n} turns while changing lane")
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

    def test_race_ends_in_order_and_starts_again(self):
        finish = {}                                 # frame and lap of each car at the flag
        for n, (cars, order, done, hud) in enumerate(self.race):
            for c, car in enumerate(cars):
                if car.place and c not in finish:
                    finish[c] = (n, car.place, car.lap, done)
        self.assertEqual(len(finish), CARS)
        byplace = sorted(finish, key=lambda c: finish[c][1])
        self.assertEqual([finish[c][1] for c in byplace], [1, 2, 3, 4])
        self.assertEqual([finish[c][0] for c in byplace], sorted(finish[c][0] for c in byplace))
        self.assertEqual(finish[byplace[0]][2], 2, "the winner does all the laps")
        first = next(n for n, r in enumerate(self.race) if r[2])
        for c in byplace:                           # they cross the line when they finish
            n = finish[c][0]
            self.assertTrue(crosses(self.race[n - 1][0][c], self.race[n][0][c]), f"car {c}")
        laps = sum(crosses(a[0][byplace[0]], b[0][byplace[0]])
                   for a, b in zip(self.race[:first + 1], self.race[1:first + 1]))
        self.assertEqual(self.race[0][0][byplace[0]].lap + laps, 3, "the line is crossed at the start of every lap and at the end")
        full = next(n for n, r in enumerate(self.race) if r[2] == CARS)
        self.assertEqual(self.race[full + 10][1], byplace)
        again = next(n for n in range(full, len(self.race)) if self.race[n][2] == 0)
        self.assertAlmostEqual(again - full, CONST["RESULT_FRAMES"], delta=2)
        self.assertEqual(self.race[again][1], list(range(CARS)))
        self.assertTrue(all(c.lap == 0 and c.place == 0 for c in self.race[again][0]))

    def test_race_waits_on_the_line_for_a_key(self):
        before, after, title, screen = self.grid
        self.assertEqual(before, after, "cars move before the key")
        self.assertEqual(title, CONST["HUD_PRESS"])
        grid = [Car(before[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
        self.check_screen(screen, grid)             # the line and the cars are drawn
        self.assertEqual([c.x for c in grid], [CONST["LINE_X"] + 1 + 2 * W * n for n in range(CARS)])
        # The first corner turns right: the right lane is its inside.
        self.assertEqual((self.wp_dir[0] - self.wp_dir[WAYPOINTS - 1]) % 16, 4)
        self.assertEqual([c.lane for c in grid], [0, 2 * WAYPOINTS] * 2)
        for c in grid:
            self.assertEqual((c.wp, c.y), (WAYPOINTS - 1, self.wp[c.wp + c.lane][1]))
        x, y = CONST["HUD_TITLE_X"], CONST["HUD_TITLE_Y"]
        written = [any(screen[k][x + 2 * i] or screen[k][x + 2 * i + 1] for k in range(y, y + CONST["HUD_TEXT_H"]))
                   for i in range(13)]
        self.assertEqual(written, [c != " " for c in "PRESS ANY KEY"])
        self.assertEqual(self.started, 0)

    def test_a_held_key_does_not_start_the_race(self):
        self.assertEqual(self.held, [CONST["WAIT_RELEASE"], CONST["WAIT_PRESS"], 0])

    def test_cars_stop_beyond_the_line_when_they_finish(self):
        full = [n for n, r in enumerate(self.race) if r[2] == CARS]
        parked = self.race[full[0] + 100][0]
        for c in parked:
            self.assertEqual((c.speed, c.dir, c.wp), (0, CONST["DIR_WEST"], WAYPOINTS - 1))
            self.assertEqual(c.x, CONST["STOP_X"] + CONST["STOP_STEP"] * c.place)
        for (f, *_), (g, *_) in zip(self.race, self.race[1:full[-1]]):
            for a, b in zip(f, g):
                self.assertEqual(b.speed == 0, b.place > 0 and b.speed == 0)
                if a.place and not a.speed:
                    self.assertEqual((a.fx, a.fy), (b.fx, b.fy), "a parked car moves")
        for n, (frame, *_) in enumerate(self.race):
            for i, a in enumerate(frame):
                self.assertTrue(self.on_track(a.x, a.y), f"frame {n} car {i}")
                for b in frame[:i]:
                    self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"frame {n}")

    def test_fast_cars_do_not_run_into_the_ones_that_finish(self):
        for tops, run in self.finishes:
            self.assertEqual([c.x for c in sorted(run[-1], key=lambda c: c.place)],
                             [CONST["STOP_X"] + CONST["STOP_STEP"] * p for p in (1, 2, 3, 4)], tops)
            for n, frame in enumerate(run):
                for i, a in enumerate(frame):
                    self.assertTrue(self.on_track(a.x, a.y), f"{tops} frame {n}")
                    for b in frame[:i]:
                        self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"{tops} frame {n}")

    def test_fuel_burns_on_the_throttle_and_not_off_it(self):
        saved = coast = 0
        for c in range(CARS):
            t = [f[c] for f in self.fuel_race]
            for n, (a, b) in enumerate(zip(t, t[1:])):
                used = a.fuel - b.fuel
                if b.place and not a.place:         # the frame in which it crosses the line
                    continue
                if b.place:
                    self.assertEqual(used, 0, f"car {c} frame {n}: burns after the flag")
                    continue
                rate = self.burn[b.speed - (b.slip > 0)]
                if b.speed > a.speed:
                    self.assertIn(used, {rate + CONST["BURN_ACCEL"], a.fuel}, f"car {c} frame {n}")
                elif b.speed < a.speed:
                    self.assertEqual(used, 0, f"car {c} frame {n}: burns when braking")
                elif used:
                    self.assertIn(used, {rate, a.fuel}, f"car {c} frame {n}")
                elif b.fuel:
                    coast += 1
                    self.assertTrue(b.dist < CONST["LIFT_DIST"] + CONST["LIFT_MAX"] + 5, f"car {c} frame {n} coasts far")
                    self.assertGreaterEqual(b.dist, CONST["LIFT_DIST"] - 5, f"car {c} frame {n} coasts in the brake zone")
        self.assertGreater(coast, 500)

    def test_lifting_early_saves_fuel(self):
        # Fuel per speed step, the distance.
        self.assertLess(self.lifted[CONST["LIFT_MAX"]], self.lifted[0] * .85)

    def test_fuel_makes_the_cars_lift_earlier(self):
        starts = [f.lift for f in self.fuel_race[0]]
        self.assertTrue(any(max(f[c].lift for f in self.fuel_race) > starts[c] for c in range(CARS)))
        finals = [f.fuel for f in self.fuel_race[-1]]
        self.assertTrue(all(c.place for c in self.fuel_race[-1]))
        self.assertLess(max(finals), CONST["FUEL_START"] // 2)
        for f in self.fuel_race:
            for c in f:
                self.assertTrue(0 <= c.lift <= CONST["LIFT_MAX"] and c.fuel <= CONST["FUEL_START"])

    def test_plan_of_the_lap(self):
        step = CONST["LIFT_STEP"]
        # Short, spare, just enough, already at the most, already at the least, last lap.
        want = [8 + step, 8 - step, 8, 40, 0, 8]
        self.assertEqual([(lap, done, lift) for lap, done, lift in self.plans],
                         [(lap, lap, w) for (lap, _, _), w in zip(self.plans, want)])

    def test_an_empty_tank_leaves_the_car_crawling(self):
        for frame in self.empty[120:]:
            self.assertLessEqual(frame[2].speed, CONST["MIN_SPEED"])
        self.assertTrue(all(f[0].speed or f[0].place for f in self.empty))
        self.assertEqual({f[2].fuel for f in self.empty}, {0})

    def test_hud_shows_the_fuel(self):
        for scene in (self.bars, self.levels):
            self.check_bars(*scene)
        self.assertEqual(self.levels[0][0].fuel, 0)
        self.assertTrue(0 < self.levels[0][2].fuel < 256, "the last drops still show")

    def check_bars(self, cars, order, screen):
        for place, c in enumerate(order):
            level = min(CONST["HUD_BAR_W"], -(-(-(-cars[c].fuel // 256)) // CONST["FUEL_BAR"]))
            x = CONST["HUD_X"] + place * CONST["HUD_CELL_W"] + CONST["HUD_SWATCH"]
            on = CONST["FUEL_BYTE"] if level > 1 else CONST["FUEL_LOW_BYTE"]
            for y in range(CONST["HUD_BAR_Y"], CONST["HUD_BAR_Y"] + CONST["HUD_BAR_H"]):
                self.assertEqual(list(screen[y][x:x + CONST["HUD_BAR_W"]]),
                                 [on] * level + [CONST["FUEL_EMPTY_BYTE"]] * (CONST["HUD_BAR_W"] - level), f"place {place}")

    def test_fuel_race_is_safe(self):
        for n, frame in enumerate(self.fuel_race):
            for i, a in enumerate(frame):
                self.assertTrue(self.on_track(a.x, a.y), f"frame {n} car {i}")
                for b in frame[:i]:
                    self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"frame {n}")

    def test_order_sorts_by_place_then_distance(self):
        self.assertEqual(self.sorted_orders, [[0, 1, 2, 3], [0, 1, 2, 3], [3, 1, 0, 2]])

    def test_order_holds_where_the_distance_saturates(self):
        # Car 3 is past the line: with the same laps it is the last one.
        self.assertEqual(self.line_orders[-1], [0, 1, 2, 3])
        self.assertTrue(all(o.index(1) < o.index(2) for o in self.line_orders), self.line_orders)

    def test_the_flag_ends_the_race_of_lapped_cars(self):
        self.assertEqual(sorted(c.place for c in self.lapped), [1, 2, 3, 4])
        self.assertEqual(max(c.lap for c in self.lapped), 4)
        self.assertLess(min(c.lap for c in self.lapped), 4)

    def test_order_follows_the_road(self):
        def along(car):                             # distance on the road, in the right lane
            if car.wp == WAYPOINTS - 1:             # its distance may be saturated
                return X_LINES * car.x
            axis = self.wp_dir[car.wp] in (4, 12)
            here, right = self.wp[car.wp + car.lane], self.wp[car.wp]
            sign = 1 if self.wp_dir[car.wp] in (4, 8) else -1
            extra = X_LINES * (here[0] - right[0]) if axis else here[1] - right[1]
            return car.dist - sign * extra
        def section(car):                           # 9 per lap: the last straight has two parts
            last = car.wp == WAYPOINTS - 1
            return car.lap * 9 + (0 if last and car.x <= CONST["LINE_X"] else car.wp + 1)
        # Where no two cars are close, the order is that of laps, corners and distance.
        checked = 0
        for n, (cars, order, done, hud) in enumerate(self.race):
            if done or n < 30:
                continue
            for a, b in zip(order, order[1:]):
                ka, kb = section(cars[a]), section(cars[b])
                steady = all((section(r[0][a]), section(r[0][b])) == (ka, kb)
                             for r in self.race[n - 10:n])
                if steady:
                    checked += 1
                    self.assertGreaterEqual(ka, kb, f"frame {n}")
                    if ka == kb:
                        self.assertLess(along(cars[a]), along(cars[b]) + CONST["RANK_MARGIN"] + 8, f"frame {n}")
        self.assertGreater(checked, 500)

    def test_hud_shows_the_result(self):
        team = [CONST[f"TEAM_{c}"] for c in range(CARS)]
        self.assertEqual(team, [sum(((p & 1) << 7 | (p >> 1 & 1) << 3 | (p >> 2 & 1) << 5 | (p >> 3 & 1) << 1) >> k
                                    for k in (0, 1)) for p in BODY_PENS])
        for screen, cars, order in (self.race_screens["result"], self.race_screens["next"]):
            self.check_screen(screen, cars)
            for place, c in enumerate(order):
                x = CONST["HUD_X"] + place * CONST["HUD_CELL_W"] + CONST["HUD_SWATCH"]
                for y in range(CONST["HUD_CELL_Y"], CONST["HUD_CELL_Y"] + CONST["HUD_SWATCH_H"]):
                    self.assertEqual(set(screen[y][x:x + CONST["HUD_SWATCH_W"]]), {team[c]}, f"place {place}")
        def title(screen):
            y, x = CONST["HUD_TITLE_Y"], CONST["HUD_TITLE_X"]
            return [screen[k][x:x + CONST["HUD_TITLE_W"]] for k in range(y, y + CONST["HUD_TEXT_H"])]
        def digit(screen, place):
            x = CONST["HUD_X"] + place * CONST["HUD_CELL_W"] + CONST["HUD_SWATCH"] + CONST["HUD_SWATCH_W"] + 1
            return [screen[k][x:x + CONST["HUD_DIGIT_W"]] for k in range(CONST["HUD_LAP_Y"], CONST["HUD_LAP_Y"] + CONST["HUD_DIGIT_H"])]
        for place in range(CARS):                   # lap 2 against lap 1
            self.assertNotEqual(digit(self.race_screens["result"][0], place), digit(self.race_screens["next"][0], place))
        self.assertNotEqual(title(self.race_screens["result"][0]), title(self.race_screens["next"][0]))
        first = next(n for n, r in enumerate(self.race) if r[2])
        self.assertEqual(self.race[first + 26][3][CARS], CONST["HUD_FINISH"])
        for n in range(first + 30, len(self.race) - 20):
            cars, order, done, hud = self.race[n]
            self.assertTrue(done == 0 or hud[CARS] == CONST["HUD_FINISH"], f"frame {n}")
        for n in range(40, first):                  # cells: lap and car, within a few frames
            cars, order, done, hud = self.race[n]
            if all(r[1] == order and [c.lap for c in r[0]] == [c.lap for c in cars] for r in self.race[n - 26:n]):
                self.assertEqual(hud[:CARS], [4 * max(1, cars[c].lap) + c for c in order], f"frame {n}")
                self.assertEqual(hud[CARS], max(1, cars[order[0]].lap), f"frame {n}")

    def test_race_runs_at_50_updates_per_second(self):
        again = [n for n, r in enumerate(self.race) if r[2] == CARS][-1]
        for (f, *_), (g, *_) in zip(self.race[:again], self.race[1:again]):
            for a, b in zip(f, g):
                if b.speed:                         # parked cars do not move
                    self.assertNotEqual((a.fx, a.fy), (b.fx, b.fy))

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
        self.check_screen(self.screen, self.last)

    def check_screen(self, screen, cars):
        bad = []
        x0, y0 = CONST["HUD_X"], CONST["HUD_TITLE_Y"]
        x1, y1 = x0 + CONST["HUD_CELL_W"] * CARS, CONST["HUD_BAR_Y"] + CONST["HUD_BAR_H"]
        for y, row in enumerate(screen):
            for x in range(80):
                if x0 <= x < x1 and y0 <= y < y1:
                    continue                        # the HUD has its own test
                left, right = self.ground[y][2 * x:2 * x + 2]
                want = (ASPHALT & 0xAA if left else GRASS) | (ASPHALT & 0x55 if right else GRASS)
                if x == CONST["LINE_X"] and 154 <= y < 198:     # chequered, over the bottom straight
                    want = 0x55 if y & 2 else 0xAA
                for car, art in zip(cars, self.sprites):
                    if 0 <= x - car.prev_x < W and 0 <= y - car.prev_y < H:
                        want = art[car.drawn_dir][(y - car.prev_y) * W + x - car.prev_x]
                if row[x] != want:
                    bad.append((x, y, hex(row[x])))
        self.assertEqual(bad[:5], [])


if __name__ == "__main__":
    unittest.main()
