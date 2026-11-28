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
    r"^([A-Z_0-9]+) *= *(0x[0-9A-Fa-f]+|-?\d+)", (PROJECT / "common.inc").read_text(), re.M)}
sys.path.insert(0, str(PROJECT / "scripts"))
import gen_circuits  # noqa: E402
import gen_tyres  # noqa: E402
CIRCUITS = gen_circuits.circuits()
CARS, SIZE, STRIDE = CONST["CAR_COUNT"], CONST["CAR_SIZE"], CONST["WP_MAX"]
WAYPOINTS = len(CIRCUITS[0].nodes)              # of the first circuit, the one of the long suite
CONST["LINE_X"] = CIRCUITS[0].line_x
CONST["STOP_X"] = CIRCUITS[0].line_x - CONST["STOP_X"]
CONST["FUEL_START"] = CIRCUITS[0].fuel
CONST["FUEL_BAR"] = -(-((CIRCUITS[0].fuel + 255) // 256) // CONST["HUD_BAR_W"])
ASPHALT, GRASS = CONST["ASPHALT_BYTE"], CONST["GRASS_BYTE"]
W, H = CONST["CAR_W"], CONST["CAR_H"]
X_LINES = 4               # a byte is as wide as 4 lines are tall
BODY_PENS = (4, 12, 10, 6)                      # TEAMS in scripts/gen_car.py
BODY_RGB = ((255, 0, 0), (0, 0, 255), (0, 255, 255), (255, 255, 0))


class Car:
    """One record of the table cars."""
    def __init__(self, raw):
        for name in ("X", "Y", "DIR", "SPEED", "MAX", "WP", "DIST", "PREV_X", "PREV_Y", "DRAWN_DIR", "LANE", "SHIFT", "TOP", "FROM", "TURN", "STEPS", "LIFT", "EXIT", "PUSH", "BURN", "AUTO", "TYRE", "GRIP", "HARD", "AERO", "DRAG", "DOWN", "BOX", "PIT", "NEXT", "STOPS", "TIMER", "PIT_LAP", "LAP", "PLACE", "FORM"):
            setattr(self, {"FROM": "frm"}.get(name, name.lower()), raw[CONST["CAR_" + name]])
        self.fuel = raw[CONST["CAR_FUEL"]] | raw[CONST["CAR_FUEL"] + 1] << 8
        self.slip = raw[CONST["CAR_SLIP"]]
        self.wear = raw[CONST["CAR_WEAR"]] | raw[CONST["CAR_WEAR"] + 1] << 8
        self.fx = self.x * 256 + raw[CONST["CAR_X_FRAC"]]
        self.fy = self.y * 256 + raw[CONST["CAR_Y_FRAC"]]


def fuel_level(fuel):
    """Bytes of the fuel bar that are on."""
    return min(CONST["HUD_BAR_W"], -(-(-(-fuel // 256)) // CONST["FUEL_BAR"]))


def crosses(before, after):
    """The car crosses the finish line, to the west on the bottom straight."""
    return after.wp == WAYPOINTS - 1 and before.x > CONST["LINE_X"] >= after.x


def body_pixels(emu):
    """Pixels of each body colour on the monitor, without the HUD, which repeats them."""
    shot = emu.capture()
    rgba = memoryview(base64.b64decode(shot["data_base64"])).cast("I")
    counts = Counter()
    for y in range(shot["height"]):                 # nor the marks of the pit places
        if y < 35 + 158:
            row = rgba[y * shot["width"]:(y + 1) * shot["width"]].tolist()
            marks = y in (35 + 96, 35 + 97)
            counts.update(row[:64 + 8 * 28] + row[64 + 8 * 52:] if marks else row)
    return counts, [counts[int.from_bytes(bytes(c) + b"\xff", "little")] for c in BODY_RGB]


def mode0_pens(byte):
    def pen(b):
        return (b >> 7 & 1) | (b >> 3 & 1) << 1 | (b >> 5 & 1) << 2 | (b >> 1 & 1) << 3
    return pen(byte), pen(byte << 1 & 0xFF)


RADIUS = 12               # of the outer corners, in lines
RIM = [14, 13, 9, 7, 5, 3, 2, 1]        # lines of asphalt over the columns of the inner ones


def ground(circuit):
    """200 rows of 160 booleans: the pixel is asphalt."""
    rows = [[False] * 160 for _ in range(200)]
    for x, y, w, h, byte in circuit.boxes():
        for py in range(y, y + h):
            rows[py][2 * x:2 * (x + w)] = [byte == "ASPHALT_BYTE"] * (2 * w)
    for kind, x, y, quadrant in circuit.corners():      # vertex, and side of the inside
        right, below = quadrant[1] == "W", quadrant[0] == "N"
        for i in range(RADIUS // 2 if kind == "OUTER" else len(RIM)):
            for j in range(RADIUS if kind == "OUTER" else RIM[i]):
                if kind == "INNER" or (RADIUS - 2 * i - 1) ** 2 + (RADIUS - j - .5) ** 2 > RADIUS ** 2:
                    rows[y + j if below else y - 1 - j][2 * x + i if right else 2 * x - 1 - i] = kind == "INNER"
    left, right = circuit.pit_x + 4, circuit.pit_x + circuit.pit - 4
    for py in range(16):                                # ramps of the pit lane
        for i in range(8):
            if 2 * i + 1 < py + .5:
                rows[108 + py][2 * left - 1 - i] = rows[108 + py][2 * right + i] = True
    return rows


HEADING_BEHIND = {0: (0, H), 4: (-W, 0), 8: (0, -H), 12: (W, 0)}   # where the trail goes, by heading


def trail_pixels(direction):
    """The H rows of W bytes of the slipstream trail of a car heading that way."""
    asphalt, white = ASPHALT, CONST["TEXT_BYTE"]
    if direction in (4, 12):                        # streaks along x
        return [[white if row in (1, 4, 6) else asphalt] * W for row in range(H)]
    left = white & CONST["LEFT_PIXEL"] | asphalt & CONST["RIGHT_PIXEL"]
    right = asphalt & CONST["LEFT_PIXEL"] | white & CONST["RIGHT_PIXEL"]
    return [[left, right] for _ in range(H)]


def read_trails(emu):
    """Of each car, (x, y) of its trail on screen, or None."""
    raw = emu.read("trails", CARS * CONST["TRAIL_SIZE"])
    size = CONST["TRAIL_SIZE"]
    return [(raw[c * size + 1], raw[c * size + 2]) if raw[c * size] else None for c in range(CARS)]


def read_trail(emu):
    """That of the player."""
    return read_trails(emu)[0]


def add_trails(screen, x, y, cars, trails, want):
    """The byte at x, y with the trails over what is there."""
    for car, trail in zip(cars, trails or ()):
        if trail and 0 <= x - trail[0] < W and 0 <= y - trail[1] < H:
            want = trail_pixels(car.drawn_dir)[y - trail[1]][x - trail[0]]
    return want


def boot(emu):
    """Runs the game until it waits for a key on the grid of the first circuit."""
    emu.load(PROJECT / "build/liftandcoast.dsk", PROJECT / "build/obj/liftandcoast.noi")
    emu.run(150)
    emu.call("input.text", {"text": 'run"liftandc\n'})
    for _ in range(1500):
        emu.run(1)
        if emu.read("waiting", 1)[0] == CONST["WAIT_STRATEGY"]:
            press(emu, 5, 0x7F)                     # past the strategy screen
        if emu.read("waiting", 1)[0] == CONST["WAIT_PRESS"] and emu.read("line_x", 1)[0] == CIRCUITS[0].line_x:
            emu.write("slow_every", 0)              # a game frame in each one, for the tests to count
            return
    raise RuntimeError("the game did not start")


def press(emu, row, mask, frames=4):
    emu.key(row, mask, True)
    emu.run(frames)
    emu.key(row, mask, False)


def start_race(emu, seed=1):
    """The key that starts the race, then the same seed whatever the moment of the key, which would
    otherwise change it: for the tests that compare what cars do in traffic, which not every race shows."""
    press(emu, 5, 0x7F, 6)
    emu.write("rand", seed)


def choose(emu, number):
    """Goes to a circuit with the right cursor."""
    for _ in range(number):
        press(emu, 0, 0xFD)
        emu.run(20)
    assert emu.read("circuit_number", 1)[0] == number


def press_title(emu):
    """Runs until the grid has PRESS ANY KEY written whole: it takes turns with the name."""
    for wanted in (False, True):
        while (emu.read("hud_drawn", CARS + 1)[CARS] == CONST["HUD_PRESS"]) != wanted:
            emu.run(1)
    emu.run(30)


def to_grid(emu, tries, step):
    """Runs until the grid waits for a key, leaving the result of a race with one."""
    for _ in range(tries):
        emu.run(step)
        waiting = emu.read("waiting", 1)[0]
        if waiting in (CONST["WAIT_RESULT"], CONST["WAIT_STRATEGY"]):
            press(emu, 5, 0x7F, 6)
        elif waiting == CONST["WAIT_PRESS"]:
            return


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Circuit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            def screen():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            grid = emu.read("cars", CARS * SIZE)
            emu.run(100)
            titles = set()
            for _ in range(300):
                emu.run(1)
                titles.add(emu.read("hud_drawn", CARS + 1)[CARS])
            press_title(emu)
            cls.grid = (grid, emu.read("cars", CARS * SIZE), titles, screen())
            cls.grid_state = emu.save()
            emu.key(5, 0x7F, True)                  # space
            emu.run(3)
            emu.key(5, 0x7F, False)
            cls.started = emu.read("waiting", 1)[0]
            if cls.started:
                raise RuntimeError("the race did not start with the key")
            cars_at = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)", (PROJECT / "build/obj/liftandcoast.noi").read_text(),
                                    re.M)[1], 16)
            for c in range(1, CARS):                # the rivals draw their aerodynamics: not for these scenes
                for name, value in (("AERO", 1), ("DRAG", 0), ("DOWN", 0)):
                    emu.write(cars_at + c * SIZE + CONST["CAR_" + name], value)
            # A race depends on the moment of the key: fixed, for the scenes not to move with it.
            # Not every seed has them all (overtakes, a car alone coasting, every corner flat out).
            emu.write("rand", 5)
            emu.write("fwk_system_frame_count", 0)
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
            cls.rects = [b[:4] for b in CIRCUITS[0].boxes() if b[4] == "ASPHALT_BYTE"]
            cls.ground = ground(CIRCUITS[0])
            words = emu.read("vel_x", 64)               # vel_y follows vel_x
            words = [int.from_bytes(words[i:i + 2], "little", signed=True) for i in range(0, 64, 2)]
            cls.velocity = list(zip(words[:16], words[16:]))
            wp = emu.read("wp_x", 6 * STRIDE)           # three lanes; wp_y follows wp_x
            cls.wp = list(zip(wp[:3 * STRIDE], wp[3 * STRIDE:]))
            cls.wp_dir = emu.read("wp_dir", WAYPOINTS)
            cls.corner_speed = emu.read("corner_speed", WAYPOINTS)
            cls.screen = [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            cls.last = cars()
            cls.last_trail = read_trails(emu)
            saved = emu.save()
            noi = (PROJECT / "build/obj/liftandcoast.noi").read_text()
            addresses = {n: int(a, 16) for n, a in re.findall(r"^DEF (\S+) (0x[0-9A-Fa-f]+)", noi, re.M)}
            address = addresses["cars"]
            def poke(car, **fields):
                for name, value in fields.items():
                    if name in ("SPEED", "MAX"):
                        value *= CONST["SPEED_STEP"]            # given in steps
                    emu.write(address + car * SIZE + CONST["CAR_" + name], value)
            # A whole race of 2 laps, its result and the start of the next one.
            emu.restore(start)
            emu.write("race_laps", 2)
            cls.race, cls.race_screens, cls.waits, shown = [], {}, [], None
            while len(cls.race) < 4000:
                emu.run(1)
                cls.race.append((cars(), list(emu.read("order", CARS)), emu.read("finished", 1)[0],
                                 list(emu.read("hud_drawn", CARS + 1))))
                done = cls.race[-1][2]
                cls.waits.append(emu.read("waiting", 1)[0])
                if shown is None and cls.waits[-1] == CONST["WAIT_RESULT"]:
                    shown = len(cls.race) - 1
                if shown is not None and len(cls.race) - shown in (100, 106, 160, 166):
                    emu.key(5, 0x7F, len(cls.race) - shown in (100, 160))
                if done == CARS and "result" not in cls.race_screens and len([r for r in cls.race if r[2] == CARS]) == 60:
                    cls.race_screens["result"] = (screen(), cls.race[-1][0], cls.race[-1][1])
                if shown is not None and not done and cls.waits[-1] == CONST["WAIT_PRESS"]:
                    break
            emu.run(40)                             # the HUD of the grid, one item a frame
            cls.race_screens["next"] = (screen(), cars(), list(emu.read("order", CARS)))
            emu.restore(cls.grid_state)             # a key held from before the grid
            emu.key(5, 0x7F, True)
            emu.run(10)
            emu.write("waiting", CONST["WAIT_RELEASE"])
            cls.held = []
            for pressed in (None, False, True):
                if pressed is not None:
                    emu.key(5, 0x7F, pressed)
                emu.run(20)
                cls.held.append(emu.read("waiting", 1)[0])
            emu.key(5, 0x7F, False)
            # A whole race with its fuel.
            emu.restore(start)
            cls.fuel_race, cls.bars = [], None
            while len(cls.fuel_race) < 7000:
                emu.run(1)
                cls.fuel_race.append(cars())
                # Half way, the bars on the screen. They are written one item a frame: wait for a
                # level that has held long enough to be on screen.
                if cls.bars is None and len(cls.fuel_race) >= 2000 and \
                        fuel_level(cls.fuel_race[-30][0].fuel) == fuel_level(cls.fuel_race[-1][0].fuel):
                    cls.bars = (cars(), list(emu.read("order", CARS)), screen())
                if len(cls.fuel_race) > 3000 and emu.read("finished", 1)[0] == CARS:
                    break
            cls.burn = emu.read("burn_rate", 17)
            # The same start lifting early or not.
            cls.lifted = {}
            for lift in (0, CONST["LIFT_MAX"]):
                emu.restore(start)
                poke(0, LIFT=lift)
                run = []
                for _ in range(380):
                    emu.run(1)
                    run.append(cars()[0])
                cls.lifted[lift] = (run[0].fuel - run[-1].fuel) / sum(c.steps for c in run)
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
            # One car alone (the others are parked), lifting early.
            emu.restore(start)
            for c in (1, 2, 3):
                poke(c, PLACE=c, SPEED=0)
            poke(0, LIFT=CONST["LIFT_MAX"])
            cls.alone = []
            for _ in range(1500):
                emu.run(1)
                cls.alone.append(cars()[0])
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
                emu.write("race_laps", 9)
                poke(0, X=CONST["LINE_X"] + 1, Y=126, PREV_X=CONST["LINE_X"] + 1, PREV_Y=126, X_FRAC=0, WP=7, LANE=0, TURN=0,
                     DIR=12, DRAWN_DIR=12, LAP=lap - 1, PLACE=0, SPEED=4, LIFT=lift, AUTO=1)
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
                for c, (x, lane) in enumerate(((63, 2), (57, 0), (51, 1), (45, 0))):
                    y = cls.wp[5 + lane * STRIDE][1]
                    poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=4, DRAWN_DIR=4, TURN=0, WP=5, LANE=lane * STRIDE,
                         SHIFT=0, SPEED=2, MAX=2, LAP=1, PLACE=places[c], X_FRAC=0, Y_FRAC=0, FORM=0, SLIP=0)
                for place in range(CARS):
                    emu.write(addresses["order"] + place, CARS - 1 - place)
                emu.run(20)
                cls.sorted_orders.append(list(emu.read("order", CARS)))
            # The straight of the line: an outer car far from its corner, behind an inner one.
            emu.restore(saved)
            for c, (x, lane) in enumerate(((50, 1), (67, 0), (73, 2), (20, 1))):
                y = cls.wp[7 + lane * STRIDE][1]
                poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=12, DRAWN_DIR=12, TURN=0, WP=7, LANE=lane * STRIDE,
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
                poke(c, X=x, Y=126, PREV_X=x, PREV_Y=126, X_FRAC=0, Y_FRAC=0, DIR=12, DRAWN_DIR=12, TURN=0, WP=7, LANE=0,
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
                y = cls.wp[5 + lane * STRIDE][1]
                poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=4, DRAWN_DIR=4, TURN=0, WP=5, LANE=lane * STRIDE,
                     SHIFT=0, SPEED=3, MAX=3)
            cls.abreast = []
            for _ in range(12):
                emu.run(1)
                cls.abreast.append((cars(), body_pixels(emu)[1]))
            # The same with the four of them trailing: the most that is drawn before the beam.
            emu.restore(saved)
            for car in cars():
                for y in range(car.prev_y, car.prev_y + H):
                    for x in range(car.prev_x, car.prev_x + W):
                        emu.write(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80 + x, ASPHALT)
            for c, (x, lane) in enumerate(((58, 0), (58, 1), (58, 2), (44, 1))):
                y = cls.wp[5 + lane * STRIDE][1]
                poke(c, X=x, Y=y, PREV_X=x, PREV_Y=y, DIR=4, DRAWN_DIR=4, TURN=0, WP=5, LANE=lane * STRIDE,
                     SHIFT=0, SPEED=3, MAX=3, PIT=0, PLACE=0)
            cls.streaked = []
            for _ in range(12):
                for c in range(CARS):
                    poke(c, SLIP=CONST["SLIP_TIME"], FROM=250)
                emu.run(1)
                cls.streaked.append((cars(), body_pixels(emu)[1], read_trails(emu)))

    def test_boxes_fit_the_screen(self):
        for circuit in CIRCUITS:
            for x, y, w, h, byte in circuit.boxes():
                self.assertTrue(0 < w <= 64 and 0 < h and x + w <= 80 and y + h <= 158, (circuit.name, x, y, w, h))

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
                (x0, y0), (x1, y1) = (self.wp[i + STRIDE * k] for k in (lane, lane + 1))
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
                    self.assertGreaterEqual(b.frm - b.dist, CONST["LEAVE_DIST"], f"car {c}")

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
                    self.assertTrue(CONST["MIN_SPEED"] <= a.speed <= 8 * CONST["SPEED_STEP"], f"{tops} frame {n}")
                    self.assertTrue(self.on_track(a.x, a.y), f"{tops} frame {n}: {a.x},{a.y}")

    def test_four_cars_on_the_top_straight_beat_the_beam(self):
        for n, (frame, reds) in enumerate(self.abreast[2:]):
            for c, car in enumerate(frame):
                body = sum(mode0_pens(b).count(BODY_PENS[c]) for b in self.sprites[c][car.drawn_dir])
                scale = max(r[c] for r in self.raster) / max(
                    sum(mode0_pens(b).count(BODY_PENS[c]) for b in s) for s in self.sprites[c])
                self.assertEqual(reds[c], body * scale, f"frame {n} car {c}")

    def test_four_trails_on_the_top_straight_beat_the_beam(self):
        self.assertTrue(all(all(trails) for _, _, trails in self.streaked[2:]), "the four trails are there")
        for n, ((frame, reds, _), (before, _, _)) in enumerate(zip(self.streaked[2:], self.streaked[1:])):
            for c, car in enumerate(frame):
                body = sum(mode0_pens(b).count(BODY_PENS[c]) for b in self.sprites[c][car.drawn_dir])
                scale = max(r[c] for r in self.raster) / max(
                    sum(mode0_pens(b).count(BODY_PENS[c]) for b in s) for s in self.sprites[c])
                self.assertEqual(reds[c], body * scale, f"frame {n} car {c}")
                self.assertNotEqual((car.fx, car.fy), (before[c].fx, before[c].fy), f"frame {n}: a frame was lost")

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
        # The heading goes from one straight to the next over 10 to 17 lines along each: 15, less the
        # TURN_LAST steps it may save and the rounding to frames.
        arcs = wiggles = 0
        for c, t in self.each():
            for n in range(1, len(t) - 80):
                if t[n].wp == t[n - 1].wp:
                    continue
                old, new = self.wp_dir[t[n - 1].wp], self.wp_dir[t[n].wp]
                done = next(k for k in range(n, n + 60) if t[k].dir == new)
                end, start = t[done - 1], t[n - 1]
                for side in (X_LINES * abs(end.fx - start.fx), abs(end.fy - start.fy)):
                    self.assertTrue(10 <= side / 256 <= 17, f"car {c} frame {n}: {side / 256}")
                self.assertFalse(t[n].shift, f"car {c} frame {n} turns while changing lane")
                after = [s for s in t[done:done + 12] if s.lane == t[done].lane and s.wp == t[done].wp]
                arcs += 1
                wiggles += not all(s.dir == new for s in after)
                turned = [t[k].dir for k in range(n, done + 1)]
                step = 1 if (new - old) % 16 == 4 else -1
                self.assertEqual(sorted(set((d - old) * step % 16 for d in turned)), [1, 2, 3, 4], f"car {c} frame {n}")
                self.assertTrue(all(t[k].speed <= self.corner_speed[t[n - 1].wp] for k in range(n, done)), f"car {c} frame {n}")
        self.assertEqual(wiggles, 0, "cars wiggle after the corners")

    def test_corners_are_fast_and_slow(self):
        self.assertGreaterEqual(len(set(self.corner_speed)), 3)
        self.assertTrue(all(CONST["MIN_SPEED"] <= v <= 5 * CONST["SPEED_STEP"] for v in self.corner_speed), self.corner_speed)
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
        result = next(n for n, w in enumerate(self.waits) if w >= CONST["WAIT_RESULT"])
        self.assertAlmostEqual(result - full, CONST["RESULT_FRAMES"], delta=2)
        again = next(n for n in range(full, len(self.race)) if self.race[n][2] == 0)
        self.assertGreater(again - result, 100, "the result goes without a key")
        self.assertEqual(self.race[again][1], [1, 2, 3, 0])
        self.assertTrue(all(c.lap == 0 and c.place == 0 for c in self.race[again][0]))

    def test_race_waits_on_the_line_for_a_key(self):
        before, after, title, screen = self.grid
        self.assertEqual(before, after, "cars move before the key")
        self.assertEqual(title, {CONST["HUD_PRESS"], CONST["HUD_NAME"]}, "the message and the name in turns")
        grid = [Car(before[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
        self.check_screen(screen, grid)             # the line and the cars are drawn
        self.assertEqual([c.x for c in grid], [CONST["LINE_X"] + 1 + 2 * W * n for n in (3, 0, 1, 2)])
        # The first corner turns right: the right lane is its inside.
        self.assertEqual((self.wp_dir[0] - self.wp_dir[WAYPOINTS - 1]) % 16, 4)
        self.assertEqual([c.lane for c in grid], [2 * STRIDE, 0, 2 * STRIDE, 0])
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
                if a.pit or b.pit:
                    self.assertEqual(used, 0 if a.pit and b.pit else used, f"car {c} frame {n}: burns in the pit")
                    continue
                if b.place and not a.place:         # the frame in which it crosses the line
                    continue
                if b.place:
                    self.assertEqual(used, 0, f"car {c} frame {n}: burns after the flag")
                    continue
                rate = self.burn[max(0, b.speed - CONST["SLIP_GAIN"] * (b.slip > 0)) >> 3]
                if b.speed > a.speed:
                    self.assertIn(used, {rate + CONST["BURN_ACCEL"], a.fuel}, f"car {c} frame {n}")
                elif b.speed < a.speed:
                    self.assertEqual(used, 0, f"car {c} frame {n}: burns when braking")
                    if a.speed - b.speed == CONST["COAST_STEP"]:
                        # (traffic may take 2 sixteenths too, elsewhere)
                        coast += CONST["LIFT_DIST"] <= b.dist < CONST["LIFT_DIST"] + CONST["LIFT_MAX"]
                elif b.fuel:                        # at a steady speed it is on the throttle
                    self.assertEqual(used, rate, f"car {c} frame {n}")
        self.assertGreater(coast, 300)

    def test_lifting_early_saves_fuel(self):
        # Fuel per speed step, the distance.
        self.assertLess(self.lifted[CONST["LIFT_MAX"]], self.lifted[0] * .85)

    def test_coasting_has_its_zone(self):
        # A car alone loses speed only to lift and brake.
        zone = lift = 0
        for a, b in zip(self.alone[200:], self.alone[201:]):
            if not b.turn and a.wp == b.wp and b.speed < a.speed <= b.top:
                zone += 1
                self.assertLess(b.dist, CONST["LIFT_DIST"] + b.lift)
                if b.dist >= CONST["LIFT_DIST"]:
                    lift += 1
                    self.assertLessEqual(a.speed - b.speed, CONST["COAST_STEP"], "it brakes in the coasting zone")
                    self.assertGreaterEqual(b.speed, min(CONST["COAST_FLOOR"], self.corner_speed[b.wp]))
        self.assertGreater(zone, 80)
        self.assertGreater(lift, 40)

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
        level = fuel_level(cars[0].fuel)
        on = CONST["FUEL_BYTE"] if level > 1 else CONST["FUEL_LOW_BYTE"]
        x = CONST["HUD_BAR_X"]
        for y in range(CONST["HUD_BAR_Y"], CONST["HUD_BAR_Y"] + CONST["HUD_BAR_H"]):
            self.assertEqual(list(screen[y][x:x + CONST["HUD_BAR_W"]]),
                             [on] * level + [CONST["FUEL_EMPTY_BYTE"]] * (CONST["HUD_BAR_W"] - level))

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
        def along(car):                             # the same for every lane, less is further
            return {0: car.y, 8: 255 - car.y, 12: 3 * car.x, 4: 255 - 3 * car.x}[self.wp_dir[car.wp]]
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
                self.assertEqual((b.fx - a.fx, b.fy - a.fy), (vx * b.steps, vy * b.steps), f"car {c}")
                self.assertTrue(CONST["MIN_SPEED"] <= b.speed <= max(a.speed, b.top))

    def test_speed_has_fractions(self):
        # The steps of a frame are whole, and their sum follows the speed in sixteenths.
        for c, t in self.each():
            steps = sum(s.steps for s in t)
            self.assertAlmostEqual(steps, sum(s.speed for s in t) / CONST["SPEED_STEP"], delta=1.5, msg=f"car {c}")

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
        self.check_screen(self.screen, self.last, self.last_trail)

    def check_screen(self, screen, cars, trail=None):
        bad = []
        for y, row in enumerate(screen):
            for x in range(80):
                if y >= 158 or y in (96, 97):
                    continue                        # panel and marks of the pit places
                left, right = self.ground[y][2 * x:2 * x + 2]
                want = (ASPHALT & 0xAA if left else GRASS) | (ASPHALT & 0x55 if right else GRASS)
                if x == CONST["LINE_X"] and (124 <= y < 156 or 108 <= y < 120):     # chequered, over the bottom straight
                    want = 0x55 if y & 2 else 0xAA
                want = add_trails(screen, x, y, cars, trail, want)
                for car, art in zip(cars, self.sprites):
                    if 0 <= x - car.prev_x < W and 0 <= y - car.prev_y < H:
                        want = art[car.drawn_dir][(y - car.prev_y) * W + x - car.prev_x]
                if row[x] != want:
                    bad.append((x, y, hex(row[x])))
        self.assertEqual(bad[:5], [])


class OtherCircuit:
    """Laps, safety, corners and screen of one circuit: cars of random speeds and a race."""
    NUMBER = None

    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        cls.circuit = CIRCUITS[cls.NUMBER]
        cls.ground, cls.count = ground(cls.circuit), len(cls.circuit.nodes)
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            choose(emu, cls.NUMBER)
            emu.run(60)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def screen():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            art = emu.read("game_car_sprites", CARS * 16 * W * H)
            cls.sprites = [[art[(c * 16 + d) * W * H:(c * 16 + d + 1) * W * H] for d in range(16)] for c in range(CARS)]
            cls.grid = (screen(), cars(), read_trails(emu))
            cls.tables = (emu.read("wp_x", 6 * STRIDE), emu.read("wp_dir", STRIDE))
            address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)",
                                    (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            waiting = emu.save()
            rng, cls.runs = random.Random(cls.NUMBER), []
            for tops in [[4, 4, 4, 4], [6, 2, 6, 2], [6, 5, 5, 2], [rng.randint(2, 6) for _ in range(CARS)]]:
                emu.restore(waiting)
                press(emu, 5, 0x7F, 6)
                emu.write("race_laps", CONST["PRACTICE"])
                for c, top in enumerate(tops):
                    emu.write(address + c * SIZE + CONST["CAR_MAX"], top * CONST["SPEED_STEP"])
                run = []
                for _ in range(1800):
                    emu.run(1)
                    run.append(cars())
                cls.runs.append((tops, run))
            cls.last = (screen(), cars(), read_trails(emu))
            emu.restore(waiting)
            press(emu, 5, 0x7F, 6)
            cls.race = []
            while len(cls.race) < 9000:
                emu.run(1)
                cls.race.append(cars())
                if len(cls.race) > 2000 and emu.read("finished", 1)[0] == CARS:
                    break
            for _ in range(100):
                emu.run(1)
                cls.race.append(cars())
            cls.final = (screen(), cars(), read_trails(emu))

    def everything(self):
        yield from self.runs
        yield "race", self.race

    def test_tables_are_those_of_the_generator(self):
        xy, dirs = self.tables
        for lane in range(3):
            for i, (x, y) in enumerate(self.circuit.wp[lane]):
                self.assertEqual((xy[lane * STRIDE + i], xy[(3 + lane) * STRIDE + i]), (x, y), (lane, i))
        self.assertEqual(list(dirs[:self.count]), self.circuit.dirs)

    def test_laps_visit_every_waypoint_in_order(self):
        for tops, run in self.everything():
            for c in range(CARS):
                steps = [b[c].wp for a, b in zip(run, run[1:]) if a[c].wp != b[c].wp]
                self.assertGreater(len(steps), self.count, f"{tops} car {c}")
                for a, b in zip(steps, steps[1:]):
                    self.assertEqual(b, (a + 1) % self.count, f"{tops} car {c}")

    def test_cars_stay_on_the_asphalt_and_do_not_overlap(self):
        inside = {}
        for tops, run in self.everything():
            for n, frame in enumerate(run):
                for i, a in enumerate(frame):
                    if (a.x, a.y) not in inside:
                        inside[a.x, a.y] = all(all(self.ground[y][2 * a.x:2 * (a.x + W)]) for y in range(a.y, a.y + H))
                    self.assertTrue(inside[a.x, a.y], f"{tops} frame {n} car {i} at {a.x},{a.y} wp {a.wp}")
                    for b in frame[:i]:
                        self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"{tops} frame {n}: {a.x},{a.y}")

    def test_no_car_moves_more_than_eight_steps_a_frame(self):
        # More would leave pixels behind. The fastest runs here would, with the slipstream.
        tops = [c.top for _, run in self.everything() for f in run for c in f]
        self.assertLessEqual(max(tops), CONST["TOP_MAX"])
        self.assertLessEqual(max(c.steps for _, run in self.everything() for f in run for c in f), 8)

    def test_cars_do_not_wiggle_after_the_corners(self):
        for tops, run in self.everything():
            for c in range(CARS):
                t = [f[c] for f in run]
                for n in range(1, len(t) - 80):
                    if t[n].wp == t[n - 1].wp:
                        continue
                    new = self.circuit.dirs[t[n].wp]
                    done = next(k for k in range(n, n + 70) if t[k].dir == new)
                    after = [s for s in t[done:done + 10] if s.lane == t[done].lane and s.wp == t[done].wp and not s.pit]
                    self.assertTrue(all(s.dir == new for s in after), f"{tops} car {c} frame {n}")

    def test_every_frame_moves_the_racing_cars(self):
        for tops, run in self.everything():
            for a, b in zip(run, run[1:]):
                for p, q in zip(a, b):
                    if q.speed:
                        self.assertNotEqual((p.fx, p.fy), (q.fx, q.fy), tops)

    def test_race_ends_with_the_cars_parked(self):
        final = sorted(self.race[-1], key=lambda c: c.place)
        self.assertEqual([c.place for c in final], [1, 2, 3, 4])
        self.assertEqual([(c.x, c.speed) for c in final],
                         [(self.circuit.line_x - 22 + CONST["STOP_STEP"] * p, 0) for p in (1, 2, 3, 4)])
        self.assertEqual(max(c.lap for c in final), self.circuit.laps)

    def test_screen_is_the_circuit_plus_the_cars(self):
        for screen, cars, trail in (self.grid, self.last, self.final):
            bad = []
            for y in range(158):
                if y in (96, 97):                 # marks of the pit places
                    continue
                for x in range(80):
                    left, right = self.ground[y][2 * x:2 * x + 2]
                    want = (ASPHALT & 0xAA if left else GRASS) | (ASPHALT & 0x55 if right else GRASS)
                    if x == self.circuit.line_x and (124 <= y < 156 or 108 <= y < 120):
                        want = 0x55 if y & 2 else 0xAA
                    want = add_trails(screen, x, y, cars, trail, want)
                    for car, art in zip(cars, self.sprites):
                        if 0 <= x - car.prev_x < W and 0 <= y - car.prev_y < H:
                            want = art[car.drawn_dir][(y - car.prev_y) * W + x - car.prev_x]
                    if screen[y][x] != want:
                        bad.append((x, y, hex(screen[y][x])))
            self.assertEqual(bad[:5], [])


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Trail(unittest.TestCase):
    """The streaks behind a car while it has slipstream."""
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        noi = (PROJECT / "build/obj/liftandcoast.noi").read_text()
        address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)", noi, re.M)[1], 16)
        cls.runs = {}
        with BluePixel(HEADLESS, ROMS) as emu:
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def box(x, y):
                return [list(emu.read(0xC000 + (k & 7) * 0x800 + (k >> 3) * 80 + x, W)) for k in range(y, y + H)]
            boot(emu)
            emu.run(60)
            saved = emu.save()
            # races of each circuit
            for number in range(len(CIRCUITS)):
                emu.restore(saved)
                choose(emu, number)
                emu.run(60)
                press(emu, 5, 0x7F, 6)
                emu.write("rand", 5)
                emu.write("fwk_system_frame_count", 0)
                emu.write("race_laps", CONST["PRACTICE"])
                run = []
                for _ in range(1500):
                    emu.run(1)
                    run.append((cars(), [(t, box(*t) if t else None) for t in read_trails(emu)]))
                cls.runs[number] = run
            # the player alone: slipstream by hand, running out
            emu.restore(saved)
            press(emu, 5, 0x7F, 6)
            emu.write("race_laps", CONST["PRACTICE"])
            for c in range(1, CARS):                       # parked out of the way, on the line
                emu.write(address + c * SIZE + CONST["CAR_PLACE"], c)
                emu.write(address + c * SIZE + CONST["CAR_SPEED"], 0)
            emu.run(500)                                   # until they stop beyond the line
            emu.write(address + CONST["CAR_SLIP"], 0)
            emu.run(2)                                     # and the trail they gave is gone
            cls.parked = [c.speed for c in cars()[1:]]
            cls.alone = []
            for n in range(900):
                if 100 <= n < 300:                         # a car ahead
                    emu.write(address + CONST["CAR_SLIP"], CONST["SLIP_TIME"])
                elif 300 <= n < 500:                       # just gone
                    emu.write(address + CONST["CAR_SLIP"], CONST["SLIP_TIME"] - 1)
                emu.run(1)
                cls.alone.append((cars()[0], read_trail(emu)))
            cls.left = [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(158)]
            cls.left_cars = cars()
            # A moment with the trail on screen, heading west, near enough the corner ahead.
            for _ in range(2000):
                emu.write(address + CONST["CAR_SLIP"], CONST["SLIP_TIME"])
                emu.run(1)
                then, where = cars()[0], read_trail(emu)
                if where and then.drawn_dir == 12 and 40 < then.dist < 150:
                    break
            else:
                raise RuntimeError("no trail heading west")
            state = emu.save()
            # One frame from the same moment: a car put where the trail goes, and the start
            # of the straight put just nearer or just farther than TRAIL_CLEAR.
            def rival():
                for name, value in zip(("X", "PREV_X", "Y", "PREV_Y"), (where[0], where[0], where[1], where[1])):
                    emu.write(address + SIZE + CONST["CAR_" + name], value)
            def driven(lines):
                return lambda: emu.write(address + CONST["CAR_FROM"], then.dist + lines)
            cls.scenes = {}
            for name, change in (("as it was", lambda: None), ("car behind", rival),
                                 ("just out of the corner", driven(CONST["TRAIL_CLEAR"] - 12)),
                                 ("well out of it", driven(CONST["TRAIL_CLEAR"] + 12))):
                emu.restore(state)
                emu.write(address + CONST["CAR_SLIP"], CONST["SLIP_TIME"])
                change()
                emu.run(1)
                cls.scenes[name] = read_trail(emu)

    def frames(self):
        """Every car in every frame: circuit, frame, car, before, all the cars, trail, its pixels."""
        for number, run in self.runs.items():
            for n, ((before, _), (now, trails)) in enumerate(zip(run, run[1:])):
                for c, (trail, pixels) in enumerate(trails):
                    yield number, n, c, before[c], now, trail, pixels

    def test_every_car_shows_it_in_every_circuit(self):
        for number, run in self.runs.items():
            for c in range(CARS):
                slip = sum(now[c].slip > 0 for now, _ in run)
                shown = sum(trails[c][0] is not None for _, trails in run)
                self.assertGreaterEqual(shown, slip // 5, f"circuit {number} car {c}: {shown} of {slip} frames")
        total = Counter(f[2] for f in self.frames() if f[5] is not None)
        self.assertTrue(all(total[c] for c in range(CARS)), total)      # the pole has little of it
        self.assertGreater(sum(total[c] for c in range(1, CARS)), 500, total)

    def test_only_behind_a_car_with_slipstream_on_a_straight(self):
        for number, n, c, before, now, trail, pixels in self.frames():
            if trail is None:
                continue
            me, where = now[c], f"circuit {number} frame {n} car {c}"
            self.assertGreater(before.slip, 0, where)
            self.assertEqual((before.pit, before.place, before.turn), (0, 0, 0), where)
            dx, dy = HEADING_BEHIND[me.drawn_dir]
            self.assertEqual(trail, (me.prev_x + dx, me.prev_y + dy), where)
            self.assertEqual(pixels, trail_pixels(me.drawn_dir), where)

    def test_it_stays_on_the_asphalt_and_off_the_cars(self):
        grounds = {n: ground(CIRCUITS[n]) for n in self.runs}
        for number, n, c, _, now, trail, _ in self.frames():
            if trail is None:
                continue
            x, y = trail
            self.assertTrue(all(all(grounds[number][r][2 * x:2 * (x + W)]) for r in range(y, y + H)),
                            f"circuit {number} frame {n} car {c}: grass at {trail}")
            for other in now:
                self.assertFalse(abs(other.prev_x - x) < W and abs(other.prev_y - y) < H,
                                 f"circuit {number} frame {n} car {c}: on a car at {trail}")

    def test_not_over_a_car_nor_just_out_of_a_corner(self):
        self.assertIsNotNone(self.scenes["as it was"])
        self.assertIsNone(self.scenes["car behind"])
        self.assertIsNone(self.scenes["just out of the corner"])
        self.assertIsNotNone(self.scenes["well out of it"])

    def shown(self, first, last):
        """Of the frames in which the road lets the trail show, whether it did."""
        return [t is not None for (c, _), (_, t) in zip(self.alone[first - 1:last - 1], self.alone[first:last])
                if c.turn == c.shift == c.pit == 0 and c.dir % 4 == 0 and c.frm - c.dist >= CONST["TRAIL_CLEAR"]]

    def test_steady_behind_a_car_blinking_when_it_is_gone_and_leaves_nothing(self):
        self.assertEqual(self.parked, [0] * (CARS - 1))
        self.assertTrue(all(trail is None for _, trail in self.alone[:100]))
        steady, leftover = self.shown(101, 300), self.shown(301, 500)
        self.assertGreater(len(steady), 40)
        self.assertGreater(len(leftover), 40)
        self.assertTrue(all(steady), "steady while a car is ahead")
        self.assertTrue(len(leftover) // 4 < sum(leftover) < len(leftover) * 3 // 4,
                        f"it blinks once the car is gone: {sum(leftover)} of {len(leftover)}")
        self.assertTrue(all(trail is None for _, trail in self.alone[500 + CONST["SLIP_TIME"] + 1:]))

    def test_the_slipstream_lasts_a_second(self):
        self.assertEqual(CONST["SLIP_TIME"], 50)
        self.assertEqual(self.alone[500 + CONST["SLIP_TIME"] - 6][0].slip > 0, True)
        self.assertEqual(self.alone[500 + CONST["SLIP_TIME"] + 1][0].slip, 0)

        grid = ground(CIRCUITS[0])
        for y in range(120, 156):                          # the straight of the line, without the cars
            for x in range(80):
                if any(0 <= x - c.prev_x < W and 0 <= y - c.prev_y < H for c in self.left_cars):
                    continue
                left, right = grid[y][2 * x:2 * x + 2]
                want = (ASPHALT & 0xAA if left else GRASS) | (ASPHALT & 0x55 if right else GRASS)
                if x == CIRCUITS[0].line_x and y >= 124:
                    want = 0x55 if y & 2 else 0xAA
                self.assertEqual(self.left[y][x], want, (x, y))


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Pace(unittest.TestCase):
    """As played: the race stands still one frame in SLOW_EVERY."""
    def test_the_race_stands_still_one_frame_in_slow_every(self):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            press(emu, 5, 0x7F, 6)
            emu.run(20)
            clock = lambda: int.from_bytes(bytes(emu.read("race_clock", 2)), "little")
            every = CONST["SLOW_EVERY"]
            for slow, frames in ((0, 500), (every, 500 * (every - 1) // every)):
                emu.write("slow_every", slow)
                emu.write("slow_left", CONST["SLOW_EVERY"])
                before = clock()
                emu.run(500)
                self.assertAlmostEqual(clock() - before, frames, delta=3, msg=f"slow_every {slow}")

    def test_not_waiting_for_the_screen_is_the_same_race(self):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.write("rand", 5)
            press(emu, 5, 0x7F, 6)
            at = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)",       # the player stops too
                               (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            emu.write(at + CONST["CAR_BOX"], 1)
            start = emu.save()
            runs = []
            for slow, no_wait in ((0, 0), (0, 1), (CONST["SLOW_EVERY"], 1)):     # and as played
                emu.restore(start)
                emu.write("slow_every", slow)
                emu.write("slow_left", CONST["SLOW_EVERY"])
                emu.write("no_wait", no_wait)
                frames = 0
                while emu.read("finished", 1)[0] < CARS:
                    emu.run(10)
                    frames += 10
                    self.assertLess(frames, 16000)
                raw = emu.read("cars", CARS * SIZE)
                cars = [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
                runs.append((frames, bytes(emu.read("results", CARS * CONST["RES_SIZE"])),
                             [(c.place, c.fuel, c.wear, c.tyre, c.stops, c.lap) for c in cars]))
        self.assertEqual(runs[1][1:], runs[0][1:])          # best laps, flag, pit times, tanks, tyres
        self.assertEqual(runs[2][1:], runs[0][1:])
        self.assertTrue(all(stops for *_, stops, _ in runs[0][2]), runs[0][2])
        self.assertLess(runs[1][0], 0.75 * runs[0][0])

    def test_the_game_ships_slow(self):
        data = (PROJECT / "data.s").read_text()
        self.assertIn("slow_every:: .db SLOW_EVERY", data)
        self.assertEqual(CONST["SLOW_EVERY"], 3)


class Geometry(unittest.TestCase):
    """The numbers tables.s and common.inc repeat from the generator."""
    def test_bottom_straight(self):
        bottom = gen_circuits.ROWS[-1]
        self.assertEqual((CONST["LINE_Y"], CONST["LINE_H"]), (bottom, gen_circuits.HEIGHT))
        self.assertEqual(CONST["PIT_LINE_Y"], bottom - 16)
        grid = re.findall(r"^    CAR [^,]+, (\d+), (LANE_\w+),", (PROJECT / "tables.s").read_text(), re.M)
        lanes = {"LANE_RIGHT": 0, "LANE_LEFT": 2}
        self.assertEqual([int(y) for y, _ in grid],
                         [gen_circuits.lane_coordinate(gen_circuits.WEST, (0, len(gen_circuits.ROWS) - 1), lanes[n])
                          for _, n in grid])
        self.assertEqual(len(grid), CARS)

    def test_generated_sources_are_current(self):
        self.assertEqual((PROJECT / "tyres.s").read_text(), gen_tyres.source())
        self.assertEqual((CONST["MENU_MAP_X"], CONST["MENU_MAP_Y"]), (gen_circuits.MAP_X, gen_circuits.MAP_Y))
        self.assertEqual((CONST["MENU_ICON_W"], CONST["MENU_ICON_H"]), (gen_tyres.W // 2, gen_tyres.H))
        text = (PROJECT / "circuits.s").read_text()
        for circuit in CIRCUITS:
            for x, y, w, h, byte in circuit.map_boxes():
                self.assertIn(f"PANEL_BOX {x}, {y}, {w}, {h}, {byte}", text)
                self.assertTrue(x + w <= 80 and CONST["MENU_ROW_Y"] - 2 <= y
                                and y + h <= CONST["MENU_ROW_Y"] - 2 + CONST["MENU_BAND_H"], (circuit.name, x, y, w, h))
        self.assertEqual(len({tuple(c.map_boxes()) for c in CIRCUITS}), len(CIRCUITS))
        self.assertEqual({c.asphalt for c in CIRCUITS}, {0, 1, 2})
        for k, circuit in enumerate(CIRCUITS):      # the byte of the header, as built
            header = text.split(f"circuit_{k}:\n")[1].splitlines()[1]
            self.assertEqual(header.split(", ")[-1], str(circuit.asphalt), circuit.name)

    def test_the_map_keeps_the_proportions_of_the_track(self):
        def cell(columns, rows):                 # width over height on screen: a byte is as wide as X_LINES lines
            return (columns[-1] - columns[0]) / (len(columns) - 1) * X_LINES / ((rows[-1] - rows[0]) / (len(rows) - 1))
        real = cell(gen_circuits.COLUMNS, gen_circuits.ROWS)
        shown = gen_circuits.MAP_COL * X_LINES / gen_circuits.MAP_ROW
        self.assertAlmostEqual(shown / real, 1, delta=.15)

    def test_tables(self):
        self.assertEqual((STRIDE, CONST["CAR_W"], CONST["CAR_H"]), (gen_circuits.WP_MAX, 2, 8))
        self.assertLess(CONST["HUD_NAME"] + len(CIRCUITS), CONST["HUD_PRESS"] + 1)
        for c in CIRCUITS:                      # the last car of the grid and the first one parked
            right = max(x for x, _ in (c.wp[0][-2], c.wp[1][-2], c.wp[2][-2]))
            self.assertLess(c.line_x + 1 + 3 * 2 * W + W, right, c.name)
            left = max(c.wp[lane][-1][0] for lane in range(3))
            self.assertGreater(4 * (c.line_x - 22 + CONST["STOP_STEP"] - left), 16, c.name)


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Selection(unittest.TestCase):
    def test_choose_a_circuit(self):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            def number():
                return emu.read("circuit_number", 1)[0]
            def area():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(158)]
            first = area()
            press(emu, 0, 0xFD, 60)             # a held key acts once
            self.assertEqual(number(), 1)
            emu.run(20)
            seen = [number()]
            for key, row in ((0xFD, 0), (0xFD, 0), (0xFD, 0), (0xFD, 0), (0xFE, 1), (0xFE, 1)):
                press(emu, row, key)
                emu.run(40)
                seen.append(number())
            self.assertEqual(seen, [1, 2, 3, 4, 0, 4, 3])       # right wraps to 0; left to the last
            for _ in range(2):
                press(emu, 0, 0xFD)
                emu.run(40)
            self.assertEqual(number(), 0)
            self.assertEqual(area(), first, "leftovers of other circuits")
            press(emu, 9, 0xF7)                 # joystick right
            emu.run(40)
            self.assertEqual(number(), 1)
            press(emu, 9, 0xFB)                 # joystick left
            emu.run(40)
            self.assertEqual(number(), 0)
            # A race, and another circuit after it.
            press(emu, 5, 0x7F, 6)
            emu.write("race_laps", 1)
            for _ in range(400):
                emu.run(20)
                if emu.read("finished", 1)[0] == CARS:
                    break
            to_grid(emu, 60, 10)
            self.assertEqual(area(), first, "leftovers of the race")
            press(emu, 0, 0xFD)
            emu.run(40)
            self.assertEqual(number(), 1)
            press(emu, 5, 0x7F, 6)
            emu.run(10)
            self.assertEqual(emu.read("waiting", 1)[0], 0)
            self.assertEqual(emu.read("race_laps", 1)[0], CIRCUITS[1].laps)
            self.assertEqual(emu.read("wp_count", 1)[0], len(CIRCUITS[1].nodes))


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Push(unittest.TestCase):
    """The order of the player: save, normal or push."""
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        right, left = (0, 0xFD), (1, 0xFE)
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def mode():
                return emu.read("push_mode", 1)[0]
            def boxes():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80 + 42, 34) for y in range(160, 171)]
            table = emu.read("push_table", 12)
            cls.burn = emu.read("burn_rate", 17)
            cls.table = [[b - 256 if b > 127 else b for b in table[4 * k:4 * k + 4]] for k in range(3)]
            cls.before = (mode(), cars()[0])
            start_race(emu)
            cls.start = emu.save()
            emu.run(60)
            cls.steps = [(mode(), cars(), boxes())]
            for key in (right, right, left, left, left, right):
                press(emu, *key)
                emu.run(20)
                cls.steps.append((mode(), cars(), boxes()))
            emu.restore(cls.start)                  # a held key acts once
            emu.run(20)
            press(emu, *right, frames=60)
            cls.held = mode()
            emu.run(5)
            emu.key(9, 0xF7, True)                  # and the joystick works too
            emu.run(4)
            emu.key(9, 0xF7, False)
            emu.run(4)
            cls.joy_top = mode()
            press(emu, 9, 0xFB)
            emu.run(4)
            cls.joy = mode()
            cls.runs = {}
            for name, key in (("save", left), ("norm", None), ("push", right)):
                emu.restore(cls.start)
                if key:
                    press(emu, *key)
                run = []
                for _ in range(1300):
                    emu.run(1)
                    run.append(cars())
                cls.runs[name] = run
            # Saving, at a speed below one step behind a car that is stopping, with and without slipstream.
            emu.restore(cls.start)
            press(emu, *left)
            address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)",
                                    (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            cls.crawl = []
            for slip in (0, 200):
                for _ in range(12):
                    for c, x in ((0, 65), (1, 60)):
                        for name, value in (("X", x), ("PREV_X", x), ("Y", 136), ("PREV_Y", 136), ("DIR", 12), ("WP", 7),
                                            ("LANE", STRIDE), ("SHIFT", 0), ("TURN", 0), ("SPEED", 16), ("SLIP", slip)):
                            emu.write(address + c * SIZE + CONST["CAR_" + name], value)
                    before = cars()[0]
                    emu.run(1)
                    cls.crawl.append((before, cars()[0]))
            emu.restore(cls.start)                  # keys pressed all the time
            cls.storm, rng = [], random.Random(5)
            while len(cls.storm) < 1500:
                emu.key(*rng.choice([right, left]), True)
                for key in (right, left):
                    emu.run(2)
                    emu.key(*key, False)
                emu.run(1)
                cls.storm.append(cars())
            emu.restore(cls.start)                  # the next race starts again in normal
            press(emu, *right)
            emu.write("race_laps", 1)
            to_grid(emu, 3000, 1)
            cls.reset = (mode(), cars()[0]) if emu.read("waiting", 1)[0] == CONST["WAIT_PRESS"] else None

    def check(self, mode, car):
        speed, burn, lift, hard = self.table[mode]
        self.assertEqual((car.push, car.burn, car.lift, car.hard), (speed & 0xFF, burn & 0xFF, lift, hard & 0xFF))

    def test_starts_in_normal(self):
        self.assertEqual(self.before[0], CONST["PUSH_NORM"])
        self.check(*self.before)

    def test_left_and_right_stop_at_the_ends(self):
        self.assertEqual([m for m, _, _ in self.steps], [1, 2, 2, 1, 0, 0, 1])
        for mode, cars, _ in self.steps:
            self.check(mode, cars[0])
            self.assertTrue(all(c.push == 0 and c.burn == 0 and c.auto for c in cars[1:]), "only the player")
            self.assertEqual(cars[0].auto, 0)

    def test_held_key_and_joystick(self):
        self.assertEqual((self.held, self.joy_top, self.joy), (2, 2, 1))

    def test_panel_lights_the_active_mode(self):
        green, grey = CONST["FUEL_BYTE"], CONST["FUEL_EMPTY_BYTE"]
        for mode, _, boxes in self.steps:
            for k in range(3):
                edge = [boxes[y][12 * k] for y in range(11)]
                self.assertEqual(set(edge), {green if k == mode else grey}, (mode, k))
                self.assertEqual({boxes[0][12 * k + x] for x in range(10)}, {green if k == mode else grey})

    def test_push_is_faster_and_thirstier(self):
        def lap_fuel(run):
            return run[0][0].fuel - run[-1][0].fuel
        fuel = {k: lap_fuel(r) for k, r in self.runs.items()}
        steps = {k: sum(f[0].steps for f in r) for k, r in self.runs.items()}
        self.assertGreater(steps["push"], steps["norm"])
        self.assertGreater(steps["norm"], steps["save"])
        self.assertGreater(fuel["push"], fuel["norm"] * 1.2)
        self.assertLess(fuel["save"], fuel["norm"] * .9)
        rivals = {k: sum(f[1].steps for f in r) for k, r in self.runs.items()}
        self.assertGreater(min(rivals.values()), 0)

    def test_burn_of_each_mode_frame_by_frame(self):
        for name, mode in (("save", 0), ("norm", 1), ("push", 2)):
            steady = 0
            run = [f[0] for f in self.runs[name][20:]]
            for n, (a, b) in enumerate(zip(run, run[1:])):
                if b.speed == a.speed and b.fuel and not b.place:
                    steady += 1
                    rate = max(0, self.burn[max(0, b.speed - CONST["SLIP_GAIN"] * (b.slip > 0)) >> 3] + self.table[mode][1])
                    self.assertEqual(a.fuel - b.fuel, rate, f"{name} frame {n}")
            self.assertGreater(steady, 300, name)

    def test_saving_at_a_crawl_does_not_drain_the_tank(self):
        slow = [(a, b) for a, b in self.crawl if b.speed <= 16]
        self.assertGreater(len(slow), 10)
        for a, b in self.crawl:
            self.assertIn(a.fuel - b.fuel, range(0, 6), f"speed {b.speed} slip {b.slip}")

    def test_the_player_decides_how_early_to_lift(self):
        for name, mode in (("save", 0), ("norm", 1), ("push", 2)):
            lifts = {f[0].lift for f in self.runs[name][20:]}
            self.assertEqual(lifts, {self.table[mode][2]}, name)
        self.assertGreater(len({f[1].lift for f in self.runs["norm"]}), 1, "the rivals still plan")

    def test_keys_all_the_time_are_safe(self):
        on = ground(CIRCUITS[0])
        for n, (f, g) in enumerate(zip(self.storm, self.storm[1:])):
            for i, a in enumerate(g):
                self.assertTrue(all(all(on[y][2 * a.x:2 * (a.x + W)]) for y in range(a.y, a.y + H)), f"{n} car {i}")
                for b in g[:i]:
                    self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"frame {n}")

    def test_the_next_race_starts_in_normal(self):
        self.assertIsNotNone(self.reset)
        self.assertEqual(self.reset[0], CONST["PUSH_NORM"])
        self.check(*self.reset)


def signed(byte):
    return byte - 256 if byte > 127 else byte


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
def grip_of(new, wear):
    """Of a tyre with that grip when new: it loses one a 256 of wear, and when worn out all
    compounds are alike."""
    if wear >> 8 >= CONST["TYRE_LIFE"]:
        return CONST["GRIP_DEAD"]
    return max(CONST["GRIP_DEAD"], new - (wear >> 8))


class Tyres(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        up, down, right = (0, 0xFE), (0, 0xFB), (0, 0xFD)
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)",
                                    (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def panel(x, w, y, h):
                return [bytes(emu.read(0xC000 + (k & 7) * 0x800 + (k >> 3) * 80 + x, w)) for k in range(y, y + h)]
            cls.grip = [signed(b) for b in emu.read("tyre_grip", 3)]
            table = emu.read("aero_table", 6)
            cls.aero = [(signed(table[2 * k]), signed(table[2 * k + 1])) for k in range(3)]
            rates = list(emu.read("tyre_rate", 9))      # a row for each asphalt: S, M, H
            cls.rates = [rates[3 * k:3 * k + 3] for k in range(3)]
            cls.asphalt = emu.read("asphalt", 1)[0]
            cls.rate = cls.rates[cls.asphalt]
            cls.speeds = list(emu.read("corner_speed", WAYPOINTS))
            cls.choices = []
            for row, mask in (None, None), down, down, up, up, up, (9, 0xFE), (9, 0xFD):
                if row is not None:
                    press(emu, row, mask)
                emu.run(40)
                cls.choices.append((emu.read("tyre_choice", 1)[0], cars()[0], emu.read("waiting", 1)[0],
                                    emu.read("circuit_number", 1)[0], panel(11, 2, 187, 9)))
            waiting = emu.save()
            cls.races, cls.seeds = {}, set()
            for compound in range(3):
                emu.restore(waiting)
                for _ in range(4):
                    if emu.read("tyre_choice", 1)[0] == compound:
                        break
                    press(emu, *down)
                    emu.run(20)
                start_race(emu)
                run = []
                while len(run) < 3500:
                    emu.run(1)
                    run.append(cars())
                emu.run(20)
                cls.races[compound] = (run, (cars()[0], panel(15, 16, 189, 5)))
            for delay in (0, 1, 2, 5):
                emu.restore(waiting)
                emu.run(delay)
                press(emu, 5, 0x7F, 6)
                emu.run(5)
                cls.seeds.add(emu.read("rand", 1)[0])
            emu.restore(waiting)                    # pushing wears more
            start_race(emu)
            press(emu, *right)
            cls.hard = []
            for _ in range(800):
                emu.run(1)
                cls.hard.append(cars())
            emu.restore(waiting)                    # the cap, and an almost worn bar
            start_race(emu)
            emu.run(20)
            emu.write(address + CONST["CAR_WEAR"] + 1, CONST["TYRE_LIFE"] - 1)
            emu.write(address + CONST["CAR_WEAR"], 250)
            emu.run(20)
            cls.low = (cars()[0], panel(15, 16, 189, 5))
            emu.run(700)
            cls.worn = (cars()[0], panel(15, 16, 189, 5))
            emu.restore(waiting)                    # hard tyres nearly worn out
            for _ in range(4):
                if emu.read("tyre_choice", 1)[0] == CONST["TYRE_H"]:
                    break
                press(emu, *down)
                emu.run(20)
            start_race(emu)
            emu.run(20)
            emu.write(address + CONST["CAR_WEAR"] + 1, CONST["TYRE_LIFE"] - 2)
            grips = int(re.search(r"^DEF tyre_grip (0x[0-9A-Fa-f]+)",
                                  (PROJECT / "build/obj/liftandcoast.noi").read_text(), re.M)[1], 16)
            emu.write(grips + CONST["TYRE_H"], -2 & 255)    # a hard that would end below a worn out one
            cls.nearly = []
            for _ in range(600):
                emu.run(1)
                cls.nearly.append(cars()[0])
            cls.by_asphalt = []                     # each surface wears by its own row
            for level in range(3):
                emu.restore(waiting)
                start_race(emu)
                emu.write("asphalt", level)
                run = []
                for _ in range(700):
                    emu.run(1)
                    run.append(cars())
                cls.by_asphalt.append(run)
            emu.restore(waiting)                    # practice: no tyres
            start_race(emu)
            emu.write("race_laps", CONST["PRACTICE"])
            for c in range(CARS):
                emu.write(address + c * SIZE + CONST["CAR_WEAR"] + 1, 15)
            cls.practice = []
            for _ in range(1500):
                emu.run(1)
                cls.practice.append(cars())
            emu.restore(waiting)                    # new tyres for the next race
            press(emu, 5, 0x7F, 6)
            emu.write("race_laps", 1)
            cls.draws = set()
            for _ in range(6):
                to_grid(emu, 300, 10)
                cls.fresh = cars()
                cls.draws.update(c.tyre for c in cls.fresh[1:])
                press(emu, 5, 0x7F, 6)
                emu.write("race_laps", 1)

    def test_up_and_down_choose_the_compound(self):
        self.assertEqual([c[0] for c in self.choices], [1, 2, 0, 2, 1, 0, 2, 0])
        for _, car, _, _, _ in self.choices:
            self.assertNotEqual(car.next, car.tyre, "the stop is for other tyres")
        for choice, car, waiting, circuit, _ in self.choices:
            self.assertEqual((car.tyre, car.wear, signed(car.grip)), (choice, 0, self.grip[choice]))
            self.assertEqual((waiting, circuit), (CONST["WAIT_PRESS"], 0), "the race has not started")
        letters = {c[0]: c[4] for c in self.choices}
        self.assertEqual(len(set(map(tuple, letters.values()))), 3)
        for c in self.choices:
            self.assertEqual(c[4], letters[c[0]], "leftovers of another letter")

    def test_the_asphalt_sets_the_wear(self):
        self.assertEqual(self.asphalt, CIRCUITS[0].asphalt)
        for level, run in enumerate(self.by_asphalt):
            seen = set()
            for c in range(CARS):
                for a, b in zip((f[c] for f in run), (f[c] for f in run[1:])):
                    if b.turn and not (a.pit or b.pit) and b.wear < CONST["TYRE_LIFE"] * 256:
                        self.assertEqual(b.wear - a.wear, self.rates[level][b.tyre] + signed(b.hard), (level, c))
                        seen.add(b.tyre)
            self.assertTrue(seen, level)
        for soft, medium, hard in self.rates:       # or the harder one would be of no use there
            self.assertGreater(soft, medium)
            self.assertGreater(medium, hard)
        for compound in range(3):                   # rougher never wears less, and somewhere more
            column = [row[compound] for row in self.rates]
            self.assertEqual(column, sorted(column))
            self.assertLess(column[0], column[2])
            self.assertGreaterEqual(column[0] - 1, 0, "SAVE takes one off: the wear is not negative")

    def test_wear_frame_by_frame(self):
        for compound, (run, _) in self.races.items():
            worn = 0
            for c in range(CARS):
                t = [f[c] for f in run]
                for n, (a, b) in enumerate(zip(t, t[1:])):
                    top = CONST["TYRE_LIFE"] * 256
                    if a.pit or b.pit:
                        continue                    # new tyres in the pit
                    if b.turn:
                        want = min(top, a.wear + self.rate[b.tyre] + signed(b.hard))
                        self.assertEqual(b.wear, want, f"car {c} frame {n}")
                        worn += 1
                    else:                           # the last frame of the arc may wear too
                        self.assertIn(b.wear - a.wear, (0, self.rate[b.tyre] + signed(b.hard)), f"car {c} frame {n}")
                    if b.wear != a.wear:
                        self.assertEqual(signed(b.grip), grip_of(self.grip[b.tyre], b.wear), f"car {c} frame {n}")
            self.assertGreater(worn, 1000)

    def test_worn_tyres_take_corners_slower(self):
        for compound, (run, _) in self.races.items():
            for c in range(CARS):
                t = [f[c] for f in run]
                for n, (a, b) in enumerate(zip(t, t[1:])):
                    if a.wp != b.wp:
                        limit = max(CONST["MIN_SPEED"], self.speeds[a.wp] + signed(a.grip) + signed(a.down))
                        self.assertLessEqual(b.speed, limit, f"car {c} frame {n}")
        # Fresh tyres against worn ones, in all the corners the cars took: the speed they entered
        # at, less what the aerodynamics adds.
        low, high = [], []
        for run, _ in self.races.values():
            for a, b in zip(run, run[1:]):
                for c in range(CARS):
                    if a[c].wp != b[c].wp and not a[c].pit:
                        sample = (b[c].speed - signed(b[c].down) - self.speeds[a[c].wp], a[c].wear >> 8)
                        (low if sample[1] < 3 else high if sample[1] >= 6 else []).append(sample[0])
        self.assertGreater(len(low), 15)
        self.assertGreater(len(high), 15)
        self.assertGreater(sum(low) / len(low), sum(high) / len(high) + 3, "worn tyres are not slower")

    def test_compounds_trade_grip_for_life(self):
        self.assertEqual(self.grip, sorted(self.grip, reverse=True))
        self.assertEqual(self.rate, sorted(self.rate, reverse=True))
        final = {k: run[-1][0].wear for k, (run, _) in self.races.items()}
        self.assertTrue(final[0] > final[1] > final[2], final)
        # The fastest corner of any circuit with the best tyres and aerodynamics stays in the entries of
        # turn_dist that were tuned (up to 6 steps).
        fastest = (max(v for c in CIRCUITS for v in c.speeds) * CONST["SPEED_STEP"] + max(self.grip)
                   + max(self.aero[k][1] for k in range(3)))
        self.assertLessEqual((fastest + CONST["SPEED_STEP"] // 2) // CONST["SPEED_STEP"], 6, "turn_dist is tuned to 6")

    def test_pushing_wears_more(self):
        steps = {b[0].wear - a[0].wear for a, b in zip(self.hard[20:], self.hard[21:])}
        compound = self.hard[-1][0].tyre
        self.assertEqual(steps, {0, self.rate[compound] + 1})
        self.assertEqual({b[1].wear - a[1].wear for a, b in zip(self.hard, self.hard[1:])},
                         {0, self.rate[self.hard[-1][1].tyre]}, "the rivals do not")

    def test_wear_has_an_end(self):
        car, _ = self.worn
        self.assertEqual(car.wear, CONST["TYRE_LIFE"] * 256)
        self.assertEqual(signed(car.grip), CONST["GRIP_DEAD"])

    def test_a_nearly_worn_tyre_is_never_worse_than_a_worn_out_one(self):
        seen = {(c.wear >> 8, signed(c.grip)) for c in self.nearly
                if c.tyre == CONST["TYRE_H"] and not c.pit and c.wear & 0xFF and c.wear >> 8 >= CONST["TYRE_LIFE"] - 2}
        self.assertTrue(seen, "it wore")
        self.assertEqual({grip for _, grip in seen}, {CONST["GRIP_DEAD"]}, "-2 - 14 would be -16")

    def test_the_grip_moves_the_top_speed(self):
        """Half the grip of its tyres is added to the top speed of a car, rounded down."""
        seen = set()
        for run, _ in self.races.values():
            for c in range(CARS):
                for a, b in zip(run, run[1:]):
                    a, b = a[c], b[c]
                    if a.pit or b.pit or b.place or not b.fuel:
                        continue
                    # form, grip and slipstream may change in the frame after the speed is set
                    want = {max(CONST["MIN_SPEED"], b.max + signed(f) + signed(b.push) + signed(b.drag)
                                + (signed(g) >> 1) + slip)
                            for f in (a.form, b.form) for g in (a.grip, b.grip)
                            for slip in ((CONST["SLIP_GAIN"],) if a.slip > 1 and b.slip else (0, CONST["SLIP_GAIN"]))}
                    self.assertIn(b.top, want, f"car {c}")
                    seen.add(signed(b.grip) >> 1)
        self.assertGreater(len(seen), 4, "new and worn tyres")

    def test_panel_shows_the_wear(self):
        scenes = [scene for _, scene in self.races.values()] + [self.low, self.worn]
        self.assertGreater(len({car.wear >> 8 for car, _ in scenes}), 2)
        for car, bar in scenes:
            level = CONST["TYRE_LIFE"] - (car.wear >> 8)
            on = CONST["TYRE_BYTE"] if level > 1 else CONST["FUEL_LOW_BYTE"]
            for row in bar:
                self.assertEqual(list(row), [on] * level + [CONST["FUEL_EMPTY_BYTE"]] * (16 - level))

    def test_practice_does_not_count_the_tyres(self):
        seen = max(b[c].speed for a, b in zip(self.practice, self.practice[1:]) for c in range(CARS)
                   if a[c].wp == 6 and b[c].wp == 7)
        self.assertEqual(seen, self.speeds[6])
        worn = 0
        for a, b in zip(self.practice, self.practice[1:]):
            for before, car in zip(a, b):
                if car.pit or car.slip or before.slip or before.form != car.form:
                    continue
                self.assertEqual(car.top, max(CONST["MIN_SPEED"],
                                              car.max + signed(car.form) + signed(car.push) + signed(car.drag)))
                worn += signed(car.grip) >> 1 != 0
        self.assertGreater(worn, 100, "with a grip that would move it")

    def test_new_race_new_tyres(self):
        for c in self.fresh:
            self.assertEqual((c.wear, signed(c.grip)), (0, self.grip[c.tyre]))
        self.assertGreaterEqual(len(self.draws), 2, "the rivals draw theirs")

    def test_the_moment_of_the_start_changes_the_race(self):
        self.assertGreater(len(self.seeds), 2)
        self.assertNotIn(0, self.seeds)


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Pit(unittest.TestCase):
    def test_a_rival_stops_early_on_worn_tyres(self):
        asked = [any(f[c].box or f[c].pit or f[c].stops for f in self.worn) for c in range(3)]
        self.assertEqual(asked, [False, True, False], "player, worn rival, fresh rival")

    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        up, down = (0, 0xFE), (0, 0xFB)
        cls.circuit = CIRCUITS[0]
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            noi = (PROJECT / "build/obj/liftandcoast.noi").read_text()
            address = int(re.search(r"^DEF cars (0x[0-9A-Fa-f]+)", noi, re.M)[1], 16)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def poke(car, **fields):
                for name, value in fields.items():
                    emu.write(address + car * SIZE + CONST["CAR_" + name], value)
            def panel(x, w, y, h):
                return tuple(bytes(emu.read(0xC000 + (k & 7) * 0x800 + (k >> 3) * 80 + x, w)) for k in range(y, y + h))
            cls.geometry = (emu.read("pit_x", 1)[0], emu.read("pit_end", 1)[0], list(emu.read("pit_places", CARS)))
            press(emu, 5, 0x7F, 6)
            start = emu.save()
            cls.orders = []
            for key in (None, down, down, down, up, up, up, up, (9, 0xFD), (9, 0xFE)):
                if key:
                    press(emu, *key)
                emu.run(40)
                car = cars()[0]
                cls.orders.append((car.box, car.next, panel(48, 7, 173, 11), panel(65, 2, 174, 9)))
            # The player stops in the first laps, alone: the rivals never do.
            emu.restore(start)
            for c in (1, 2, 3):
                poke(c, PIT_LAP=99)
            press(emu, *down)
            cls.stop = []
            while len(cls.stop) < 3000:
                emu.run(1)
                cls.stop.append(cars())
                if cls.stop[-1][0].stops and not cls.stop[-1][0].pit:
                    break
            for _ in range(40):
                emu.run(1)
                cls.stop.append(cars())
            cls.ok = panel(48, 7, 173, 11)
            # A rival does not wait for its lap on worn out tyres; the player is not told.
            emu.restore(start)
            for c in range(CARS):
                poke(c, PIT_LAP=99)
            for c in (0, 1):
                emu.write(address + c * SIZE + CONST["CAR_WEAR"] + 1, CONST["TYRE_WORN"])
            cls.worn = []
            while len(cls.worn) < 3000 and (not cls.worn or min(c.lap for c in cls.worn[-1][:3]) < 3):
                emu.run(1)
                cls.worn.append(cars())
            # All of them on the same lap.
            emu.restore(start)
            for c in range(CARS):
                poke(c, BOX=1, AUTO=1, PIT_LAP=2)
            cls.crowd = []
            while len(cls.crowd) < 4000:
                emu.run(1)
                cls.crowd.append(cars())
                if all(c.stops and not c.pit for c in cls.crowd[-1]):
                    break
            # Nobody goes in when the leader is on the last lap.
            emu.restore(start)
            emu.write("race_laps", 2)
            for c in range(CARS):
                poke(c, BOX=1)
            cls.last = []
            while len(cls.last) < 3000 and emu.read("finished", 1)[0] < CARS:
                emu.run(1)
                cls.last.append(cars())
            # Coming out, one waits for a car that comes down the right lane.
            emu.restore(start)
            x = cls.geometry[0] + 6
            for c in range(1, CARS):
                poke(c, WP=1, X=10, Y=24, PREV_X=10, PREV_Y=24, DIR=4, DRAWN_DIR=4)
            poke(0, PIT=CONST["PIT_OUT"], X=x, PREV_X=x, Y=110, PREV_Y=110, Y_FRAC=128, DIR=12, WP=7, LANE=0, LAP=2)
            poke(1, X=x + 14, PREV_X=x + 14, Y=126, PREV_Y=126, DIR=12, DRAWN_DIR=12, WP=7, LANE=0, TURN=0, SPEED=64, LAP=2)
            cls.merge = []
            for _ in range(200):
                emu.run(1)
                cls.merge.append(cars())
            # The flag falls while a car comes out: its race ends there.
            emu.restore(start)
            poke(0, PIT=CONST["PIT_OUT"], X=x + 2, PREV_X=x + 2, Y=110, PREV_Y=110, Y_FRAC=128, DIR=12, WP=7, LANE=0, LAP=2)
            emu.write("finished", 1)
            emu.run(60)
            cls.flag = cars()[0]
            # Traffic of the pit, with the other cars far away.
            pit_x, pit_end, places = cls.geometry
            def scene(frames, *which):
                emu.restore(start)
                for c in range(CARS):
                    poke(c, WP=1, X=10 + 3 * c, Y=14, PREV_X=10 + 3 * c, PREV_Y=14, DIR=4, DRAWN_DIR=4, SPEED=32, MAX=32, LAP=2)
                for car, fields in which:
                    fields = dict(dict(WP=7, DIR=12, DRAWN_DIR=12, LANE=0, SHIFT=0, TURN=0, SLIP=0, X_FRAC=0, Y_FRAC=128), **fields)
                    poke(car, PREV_X=fields["X"], PREV_Y=fields["Y"], **fields)
                run = []
                for _ in range(frames):
                    emu.run(1)
                    run.append(cars())
                return run
            stop, lane = CONST["PIT_STOP"], CONST["PIT_LANE"]
            cls.blocked = scene(90, (0, dict(PIT=lane, X=52, Y=110)), (1, dict(PIT=stop, TIMER=200, X=40, Y=110)))
            cls.waiting = scene(90, (0, dict(PIT=stop, TIMER=1, X=places[0], Y=99)),
                                (1, dict(PIT=stop, TIMER=200, X=places[0] + 3, Y=110)))
            emu.restore(start)                      # the flag falls with two of them on the way out
            cls.queue = scene(0)
            for c, x in ((0, pit_x + 8), (1, pit_x + 13)):
                poke(c, WP=7, DIR=12, LANE=0, SHIFT=0, TURN=0, PIT=CONST["PIT_OUT"], X=x, PREV_X=x, Y=110, PREV_Y=110)
            emu.write("finished", 1)
            emu.run(200)
            cls.queue = cars()
            cls.passing = scene(4, (0, dict(PIT=stop, TIMER=200, X=45, Y=110)),
                                (1, dict(X=48, Y=136, LANE=STRIDE, SPEED=64, MAX=64, FROM=250)))
            cls.busy = scene(6, (0, dict(X=pit_end - 2, Y=126, BOX=1, SPEED=64, MAX=64)),
                             (1, dict(PIT=lane, X=pit_end - 6, Y=110)))
            cls.free = scene(8, (0, dict(X=pit_end - 2, Y=126, BOX=1, SPEED=64, MAX=64)))
            cls.slipping = scene(60, (0, dict(X=pit_end - 2, Y=126, BOX=1, SLIP=CONST["SLIP_TIME"], SPEED=64, MAX=64)))
            cls.right = scene(12, (0, dict(X=55, Y=136, LANE=STRIDE, BOX=1, SLIP=200, SPEED=64, MAX=64, FROM=250)))
            cls.stays = scene(12, (0, dict(X=55, Y=136, LANE=STRIDE, BOX=0, SLIP=200, SPEED=64, MAX=64, FROM=250)))
            # Without a stop one ends behind those that stopped.
            emu.restore(start)
            emu.write("race_laps", 2)
            poke(0, MAX=96)
            for c in (1, 2, 3):
                poke(c, STOPS=1, PIT_LAP=99)
            for _ in range(300):
                emu.run(10)
                if emu.read("finished", 1)[0] == CARS:
                    break
            emu.run(40)
            cls.penalty = (cars(), list(emu.read("order", CARS)))

    def test_orders_of_the_player(self):
        self.assertEqual([o[0] for o in self.orders], [0, 1, 0, 1, 1, 1, 1, 1, 0, 0])
        self.assertEqual([o[1] for o in self.orders], [2, 2, 2, 2, 0, 2, 0, 2, 2, 0])       # never M, which it wears
        for a in self.orders:
            for b in self.orders:
                self.assertEqual(a[2] == b[2], a[0] == b[0], "NO or YES")
                self.assertEqual(a[3] == b[3], a[1] == b[1], "letter of the next tyres")
        self.assertNotIn(self.ok, [o[2] for o in self.orders])

    def test_a_race_takes_two_compounds(self):
        # Whatever is ordered, before a stop and after it, is not what the car wears.
        for run in (self.stop, self.crowd):
            for n, frame in enumerate(run):
                for c, car in enumerate(frame):
                    self.assertNotEqual(car.next, car.tyre, f"frame {n} car {c}")
        for c in range(CARS):
            first, last = self.crowd[0][c], self.crowd[-1][c]
            self.assertEqual(last.stops, 1)
            self.assertNotEqual(last.tyre, first.tyre, f"car {c}")

    def test_a_stop_step_by_step(self):
        t = [f[0] for f in self.stop]
        states = [b.pit for a, b in zip(t, t[1:]) if a.pit != b.pit]
        self.assertEqual(states, [1, 2, 3, 4, 5, 6, 7, 0])
        pit_x, pit_end, places = self.geometry
        stopped = [s for s in t if s.pit == CONST["PIT_STOP"]]
        self.assertEqual({(s.x, s.y >> 1) for s in stopped}, {(places[0], CONST["PIT_GARAGE_Y"] >> 1)})
        self.assertAlmostEqual(len(stopped), CONST["PIT_TIME"], delta=2)
        for a, b in zip(t, t[1:]):
            if a.pit and b.pit:
                self.assertEqual(a.fuel, b.fuel, "burns in the pit")
                if b.pit > 1:
                    self.assertLessEqual(b.speed, CONST["PIT_SPEED"])
        out = t[-1]
        self.assertEqual((out.stops, out.box, out.tyre, out.lane, out.shift), (1, 0, CONST["TYRE_H"], 0, 0))
        self.assertLess(out.wear, 300)
        inside = [s for s in t if s.pit]
        self.assertEqual(inside[-1].lap, inside[0].lap + 1, "the line crosses the pit")
        on = ground(self.circuit)
        for s in t:
            self.assertTrue(all(all(on[y][2 * s.x:2 * (s.x + W)]) for y in range(s.y, s.y + H)), (s.x, s.y, s.pit))

    def test_four_stops_at_once(self):
        self.assertTrue(all(c.stops == 1 for c in self.crowd[-1]), [c.stops for c in self.crowd[-1]])
        self.assertGreaterEqual(max(sum(c.pit > 0 for c in f) for f in self.crowd), 2)
        on, inside = ground(self.circuit), {}
        for n, f in enumerate(self.crowd):
            for i, a in enumerate(f):
                if (a.x, a.y) not in inside:
                    inside[a.x, a.y] = all(all(on[y][2 * a.x:2 * (a.x + W)]) for y in range(a.y, a.y + H))
                self.assertTrue(inside[a.x, a.y], f"frame {n} car {i} at {a.x},{a.y} state {a.pit}")
                for b in f[:i]:
                    self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"frame {n} car {i}")

    def test_the_pit_is_closed_on_the_last_lap(self):
        self.assertTrue(all(c.place for c in self.last[-1]))
        for f in self.last:
            if max(c.lap for c in f) == 2:
                self.assertTrue(all(b.pit or not a.pit for a, b in zip(f, f)))
        late = [(a, b) for a, b in zip(self.last, self.last[1:]) if max(c.lap for c in a) >= 2]
        self.assertTrue(late)
        for a, b in late:
            for p, q in zip(a, b):
                self.assertFalse(q.pit and not p.pit, "goes in on the last lap")

    def test_coming_out_yields(self):
        waited = [f for f in self.merge if f[0].pit == CONST["PIT_OUT"] and f[0].speed == 0]
        self.assertGreater(len(waited), 5)
        self.assertTrue(any(not f[0].pit for f in self.merge), "and comes out in the end")
        for n, f in enumerate(self.merge):
            a, b = f[0], f[1]
            self.assertFalse(abs(a.x - b.x) < W and abs(a.y - b.y) < H, f"frame {n}")
        go = next(f for f in self.merge if f[0].pit == CONST["PIT_MERGE"])
        self.assertTrue(go[1].x < go[0].x - 4 or go[1].wp != 7, "the other has passed")

    def test_the_flag_reaches_the_queue_of_the_pit(self):
        self.assertTrue(self.queue[0].place and self.queue[1].place, "the race would never end")

    def test_traffic_in_the_pit(self):
        for f in self.blocked:
            self.assertGreaterEqual(f[0].x - f[1].x, CONST["PIT_NEAR"], "runs into the car ahead")
        self.assertEqual(self.blocked[-1][0].speed, 0)
        self.assertEqual({f[0].pit for f in self.waiting[5:]}, {CONST["PIT_STOP"]}, "leaves its garage into another")
        self.assertIn(0, {f[1].lane for f in self.passing}, "a car in the pit is not in the right lane")
        self.assertEqual({f[0].pit for f in self.busy}, {0}, "goes in too near another")
        self.assertTrue(any(f[0].pit for f in self.free))

    def test_it_goes_to_the_right_lane_for_the_pit(self):
        self.assertEqual(self.right[-1][0].lane, 0)
        self.assertEqual(self.stays[-1][0].lane, STRIDE, "with the slipstream it would stay")

    def test_the_slipstream_does_not_wait_in_the_pit(self):
        inside = [f[0] for f in self.slipping if f[0].pit]
        self.assertGreater(len(inside), 30, "it went in")
        self.assertEqual({c.slip for c in inside}, {0}, "or it would come out with it, and nobody ahead")

    def test_the_flag_in_the_pit(self):
        self.assertGreater(self.flag.place, 1)
        self.assertEqual(self.flag.speed, 0)

    def test_no_stop_goes_behind(self):
        cars, order = self.penalty
        self.assertEqual(cars[0].stops, 0)
        self.assertEqual(order[-1], 0)
        self.assertEqual([cars[c].place for c in order[:3]], sorted(cars[c].place for c in order[:3]))
        self.assertLess(cars[0].place, 4, "it crossed the line ahead of some of them")

    def test_geometry_is_that_of_the_generator(self):
        c = self.circuit
        self.assertEqual(self.geometry, (c.pit_x, c.pit_x + c.pit, c.places))


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Aero(unittest.TestCase):
    """The aerodynamics of the menu: straights, middle or corners."""
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        key_a, fire2 = (8, 0xDF), (9, 0xDF)
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def letter(x=CONST["HUD_AERO_X"], y=CONST["HUD_AERO_Y"]):
                return tuple(bytes(emu.read(0xC000 + (k & 7) * 0x800 + (k >> 3) * 80 + x, 2))
                             for k in range(y, y + CONST["HUD_TEXT_H"]))
            table = emu.read("aero_table", 6)
            cls.table = [(signed(table[2 * k]), signed(table[2 * k + 1])) for k in range(3)]
            cls.grip = [signed(b) for b in emu.read("tyre_grip", 3)]
            cls.speeds = list(emu.read("corner_speed", WAYPOINTS))
            cls.menu = []
            for key in (None, key_a, key_a, key_a, fire2, fire2, fire2):
                if key:
                    press(emu, *key)
                emu.run(40)
                car = cars()[0]
                cls.menu.append((emu.read("aero_choice", 1)[0], car, emu.read("waiting", 1)[0], letter()))
            cls.start = emu.save()
            cls.tyres = {}                          # the letters of the tyres, to compare
            for _ in range(3):
                press(emu, 0, 0xFE)
                emu.run(40)
                cls.tyres[emu.read("tyre_choice", 1)[0]] = letter(CONST["HUD_TYRE_X"], CONST["HUD_TYRE_Y"])
            cls.runs, cls.rivals = {}, set()
            for aero in range(3):
                emu.restore(cls.start)
                for _ in range(4):                  # a few tries: a broken key must fail, not hang
                    if emu.read("aero_choice", 1)[0] == aero:
                        break
                    press(emu, *key_a)
                    emu.run(20)
                press(emu, 5, 0x7F, 6)
                run = []
                while len(run) < 3000:
                    emu.run(1)
                    run.append(cars())
                cls.runs[aero] = run
                cls.rivals.update(c.aero for c in run[0][1:])
            for _ in range(5):                      # the draw of the rivals changes with the race
                emu.restore(cls.start)
                emu.run(7 * _)
                press(emu, 5, 0x7F, 6)
                emu.run(3)
                cls.rivals.update(c.aero for c in cars()[1:])

    def test_the_key_goes_round_the_three(self):
        self.assertEqual([m[0] for m in self.menu], [1, 2, 0, 1, 2, 0, 1])
        for choice, car, waiting, _ in self.menu:
            self.assertEqual((car.aero, signed(car.drag), signed(car.down)), (choice,) + self.table[choice])
            self.assertEqual(waiting, CONST["WAIT_PRESS"], "the race does not start")

    def test_letters_of_the_panel(self):
        letters = {m[0]: m[3] for m in self.menu}
        self.assertEqual(len(set(letters.values())), 3)
        for choice, _, _, letter in self.menu:
            self.assertEqual(letter, letters[choice], "leftovers of another letter")
        # S M C: the first two are those of the soft and medium tyres, C is no tyre's
        self.assertEqual(len(self.tyres), 3)
        self.assertEqual(letters[CONST["AERO_S"]], self.tyres[CONST["TYRE_S"]])
        self.assertEqual(letters[CONST["AERO_M"]], self.tyres[CONST["TYRE_M"]])
        self.assertNotIn(letters[CONST["AERO_C"]], self.tyres.values())

    def test_the_straights_and_the_corners_pull_opposite_ways(self):
        self.assertGreater(self.table[0][0], 0)
        self.assertLess(self.table[0][1], 0)
        self.assertEqual(self.table[1], (0, 0))
        self.assertEqual((self.table[0][0], self.table[0][1]), (-self.table[2][0], -self.table[2][1]))
        top = {k: max(f[0].speed for f in run[200:] if not f[0].turn) for k, run in self.runs.items()}
        self.assertGreater(top[0], top[1])
        self.assertGreater(top[1], top[2])

    def test_corner_limit_includes_the_aerodynamics(self):
        for aero, run in self.runs.items():
            checked = 0
            for a, b in zip(run, run[1:]):
                if a[0].wp != b[0].wp:
                    limit = max(CONST["MIN_SPEED"], self.speeds[a[0].wp] + signed(a[0].grip) + self.table[aero][1])
                    self.assertLessEqual(b[0].speed, limit, f"aero {aero}")
                    checked += 1
            self.assertGreater(checked, 5)
        slow = {k: min(b[0].speed - self.speeds[a[0].wp] for a, b in zip(run, run[1:])
                       if a[0].wp != b[0].wp and not a[0].pit and a[0].speed >= self.speeds[a[0].wp]) for k, run in self.runs.items()}
        self.assertLessEqual(slow[0], self.table[0][1] + signed(self.runs[0][0][0].grip) + CONST["SPEED_STEP"])

    def test_the_straights_include_it_too(self):
        for aero, run in self.runs.items():
            for f in run[100:]:
                car = f[0]
                self.assertLessEqual(car.speed, CONST["MIN_SPEED"] * 0 + car.top + CONST["SPEED_STEP"], f"aero {aero}")
            self.assertTrue(any(f[0].top != run[0][0].top for f in run), "form, slipstream and push move it")
        base = {k: run[0][0].top for k, run in self.runs.items()}
        self.assertEqual(base[0] - base[1], self.table[0][0])
        self.assertEqual(base[2] - base[1], self.table[2][0])

    def test_rivals_draw_theirs_and_it_applies_from_the_start(self):
        self.assertGreaterEqual(len(self.rivals), 2)
        for aero, run in self.runs.items():
            self.assertEqual(run[0][0].aero, aero)
            for c in run[0][1:]:
                self.assertEqual((signed(c.drag), signed(c.down)), self.table[c.aero])


for _number, _circuit in enumerate(CIRCUITS[1:], 1):
    _name = "Circuit" + _circuit.name.title().replace(" ", "")
    globals()[_name] = unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")(
        type(_name, (OtherCircuit, unittest.TestCase), {"NUMBER": _number}))


def glyphs():
    """The font of the framework: per character, 9 rows of 2 bytes; 0 pixels are transparent."""
    source = (GLASNOST / "framework/src/ui/text.inc").read_text().split("_fwk_text_default_small_digits")[0]
    data = [int(v, 16) for v in re.findall(r"0x([0-9a-fA-F]{2})", source)]
    order = "!" + " " * 8 + "0123456789?@ABCDEFGHIJKLMNOPQRSTUVWXYZ:/->"
    return {c: [data[18 * k + 2 * y:18 * k + 2 * y + 2] for y in range(9)]
            for k, c in enumerate(order) if c != " "}


def over(ink, ground):
    mask = (0xAA if ink & 0xAA else 0) | (0x55 if ink & 0x55 else 0)
    return ink | (ground & ~mask & 0xFF)


def zeros(text):
    """The font draws 0 as O."""
    return text.replace("0", "O")


def read_text(screen, x, y, cells, ground=0):
    """The text on the screen, '#' where there is none known; 0 reads as O."""
    font = dict(glyphs())
    text, solid = CONST["TEXT_BYTE"], CONST["TEXT_BYTE"]
    font[" "] = [[0, 0] for _ in range(9)]
    dot = [[CONST["RIGHT_PIXEL"] if r in (6, 7) else 0, 0] for r in range(9)]
    plus = [[solid, CONST["LEFT_PIXEL"]] if r == 4 else [CONST["RIGHT_PIXEL"] if 2 <= r <= 6 else 0, 0]
            for r in range(9)]
    font["."], font["+"] = dot, plus
    out = ""
    for k in range(cells):
        found = [screen[y + r][x + 2 * k:x + 2 * k + 2] for r in range(9)]
        for c, art in font.items():
            if all(found[r][i] == over(art[r][i], ground) for r in range(9) for i in range(2)):
                out += c
                break
        else:
            out += "#"
    return zeros(out.rstrip())


def seconds(frames):
    tenths = min(frames, 4999) // 5
    return f"{tenths // 10}.{tenths % 10}"


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Result(unittest.TestCase):
    """The screen after the race."""
    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        noi = (PROJECT / "build/obj/liftandcoast.noi").read_text()
        cls.at = {n: int(a, 16) for n, a in re.findall(r"^DEF (\S+) (0x[0-9A-Fa-f]+)", noi, re.M)}
        with BluePixel(HEADLESS, ROMS) as emu:
            boot(emu)
            emu.run(60)
            def screen():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def records():
                raw = emu.read("results", CARS * CONST["RES_SIZE"])
                out = []
                for i in range(CARS):
                    r = raw[i * CONST["RES_SIZE"]:(i + 1) * CONST["RES_SIZE"]]
                    word = lambda k: r[CONST[k]] | r[CONST[k] + 1] << 8
                    out.append(dict(best=word("RES_BEST"), time=word("RES_TIME"), pit=word("RES_PITTIME"),
                                    tyre=r[CONST["RES_TYRE"]], stoplap=r[CONST["RES_STOPLAP"]]))
                return out
            def poke(name, offset, *values):
                for k, v in enumerate(values):
                    emu.write(cls.at[name] + offset + k, v)
            def show():
                for _ in range(600):
                    emu.run(1)
                    if emu.read("waiting", 1)[0] == CONST["WAIT_RESULT"]:
                        break
                emu.run(2)
            press_title(emu)
            cls.grid = screen()
            start = emu.save()
            def race(pit):
                """A whole race; the player stops on lap 6 when pit."""
                emu.restore(start)
                emu.key(5, 0x7F, True)      # sampled from the key: the pole crosses the line at once
                samples, held = [], 0
                for n in range(12000):
                    if n == 6:
                        emu.key(5, 0x7F, False)
                    emu.run(1)
                    now = cars()
                    clock = emu.read("race_clock", 2)
                    samples.append((clock[0] | clock[1] << 8, now))
                    if pit and held == 0 and now[0].lap == 6:
                        emu.key(0, 0xFB, True)
                        held = len(samples)
                    if held and len(samples) == held + 4:
                        emu.key(0, 0xFB, False)
                    if emu.read("finished", 1)[0] == CARS:
                        return samples
                raise RuntimeError("the race did not end")
            cls.samples = race(True)
            full = emu.save()
            show()
            cls.records, cls.last, cls.shown = records(), cars(), screen()
            cls.fuel_bar = emu.read("fuel_bar", 1)[0]
            emu.run(600)
            cls.later = (emu.read("waiting", 1)[0], cars(), screen())
            press(emu, 5, 0x7F, 6)
            emu.run(60)
            cls.menu = emu.read("waiting", 1)[0]
            press(emu, 5, 0x7F, 6)
            emu.run(100)
            cls.back = (emu.read("waiting", 1)[0], cars(), screen())
            # A key held when the result appears does not skip it.
            emu.restore(full)
            emu.key(5, 0x7F, True)
            emu.run(CONST["RESULT_FRAMES"] + 100)
            cls.held = [emu.read("waiting", 1)[0]]
            emu.key(5, 0x7F, False)
            emu.run(10)
            cls.held.append(emu.read("waiting", 1)[0])
            # Made up: a lapped car, a time past the minute, gaps too long, no lap timed.
            emu.restore(full)
            order = sorted(range(CARS), key=lambda i: (not cls.records_of(cars())[i], cars()[i].place))
            first, second, third, fourth = order
            size = CONST["RES_SIZE"]
            def word(car, field, value):
                poke("results", car * size + CONST[field], value & 255, value >> 8)
            word(first, "RES_TIME", 3002)
            word(second, "RES_TIME", 3002 + 5200)
            word(third, "RES_BEST", 0xFFFF)
            word(first, "RES_BEST", 403)            # the same tenth: both marked
            word(second, "RES_BEST", 401)
            word(fourth, "RES_BEST", 405)
            poke("cars", fourth * SIZE + CONST["CAR_LAP"], CIRCUITS[0].laps - 2)
            show()
            cls.made = (order, screen())
            cls.quiet = race(False)
            show()
            cls.unstopped = (records(), cars(), screen())

    @staticmethod
    def records_of(cars):
        return [c.stops for c in cars]

    @staticmethod
    def order_of(cars):
        """Numbers of the cars by their final place: those that did not stop, behind."""
        return sorted(range(CARS), key=lambda i: cars[i].place + (0 if cars[i].stops else CARS))

    def row(self, screen, place, player):
        y = CONST["RES_ROWS_Y"] + place * CONST["RES_ROW_H"]
        ground = CONST["PANEL_LINE"] if player else 0
        columns = (("POS", 3, 1), ("NAME", CONST["RES_NAME_X"], 6), ("GAP", CONST["RES_GAP_X"], 8),
                   ("TYRE", CONST["RES_TYRE_X"], 4), ("PIT", CONST["RES_PIT_X"], 3), ("BEST", CONST["RES_BEST_X"], 6))
        return {name: read_text(screen, x, y, n, ground) for name, x, n in columns}

    def measured(self, car):
        """Best lap, time at the flag, frames in the pit and lap it went in, from the trace."""
        crossings, flag, pit, lap = [], None, 0, 0
        for (_, a), (clock, b) in zip(self.samples, self.samples[1:]):
            if b[car].lap != a[car].lap:
                crossings.append(clock)
            if b[car].place and not a[car].place:
                crossings.append(clock)
                flag = clock
            if b[car].pit and not b[car].place:
                pit += 1
                lap = lap or b[car].lap
        return min(y - x for x, y in zip(crossings, crossings[1:])), flag, pit, lap

    def test_what_is_noted_is_what_happened(self):
        for car, record in enumerate(self.records):
            best, flag, pit, lap = self.measured(car)
            self.assertAlmostEqual(record["best"], best, delta=1, msg=f"best of {car}")
            self.assertAlmostEqual(record["time"], flag, delta=1, msg=f"time of {car}")
            self.assertAlmostEqual(record["pit"], pit, delta=2, msg=f"pit of {car}")
            self.assertEqual(record["stoplap"], lap, f"stop lap of {car}")
            self.assertEqual(record["tyre"], self.samples[0][1][car].tyre)
            self.assertEqual(self.last[car].stops, 1)

    def test_the_table_says_it(self):
        names = ("YOU", "BLUE", "CYAN", "YELLOW")
        order = self.order_of(self.last)
        won = self.records[order[0]]
        fastest = min(r["best"] for r in self.records) // 5
        for place, car in enumerate(order):
            record, c = self.records[car], self.last[car]
            row = self.row(self.shown, place, car == 0)
            if place == 0:
                minutes, rest = divmod(won["time"], 3000)
                gap = f"{minutes}:{rest // 500}{rest % 500 // 50}.{rest % 50 // 5}"
            else:
                gap = "+" + seconds(record["time"] - won["time"])
            best = seconds(record["best"]) + ("!" if record["best"] // 5 == fastest else "")
            want = dict(POS=str(place + 1), NAME=names[car], GAP=gap, TYRE="SMH"[record["tyre"]] + ">" + "SMH"[c.tyre],
                        PIT=f"{record['stoplap']:2d}".rstrip(), BEST=best)
            self.assertEqual(row, {k: zeros(v) for k, v in want.items()}, f"place {place + 1}")
        self.assertEqual(read_text(self.shown, 29, 8, 11), "RACE RESULT")
        self.assertEqual(read_text(self.shown, 48, CONST["RES_CIRCUIT_Y"], 4), "LAPS")
        self.assertEqual(read_text(self.shown, 42, CONST["RES_CIRCUIT_Y"], 2), zeros(str(CIRCUITS[0].laps)))

    def test_the_lines_of_the_player(self):
        place = self.order_of(self.last).index(0)
        me = self.last[0]
        self.assertEqual(read_text(self.shown, CONST["RES_FINISH_X"], CONST["RES_GRID_Y"], 1), str(place + 1))
        self.assertEqual(read_text(self.shown, CONST["RES_GAINED_X"], CONST["RES_GRID_Y"], 1), zeros(str(CARS - 1 - place)))
        self.assertEqual(read_text(self.shown, CONST["RES_AERO_X"], CONST["RES_FUEL_Y"], 1), "SMC"[me.aero])
        self.assertEqual(read_text(self.shown, CONST["RES_PITTIME_X"], CONST["RES_PIT_Y"], 5),
                         zeros(seconds(self.records[0]["pit"])))
        bar = self.shown[CONST["RES_FUEL_Y"] + 3][CONST["RES_BAR_X"]:CONST["RES_BAR_X"] + CONST["HUD_BAR_W"]]
        level = min(CONST["HUD_BAR_W"], -(-((me.fuel + 255) // 256) // self.fuel_bar))
        self.assertEqual(list(bar), [CONST["FUEL_BYTE"]] * level + [CONST["FUEL_EMPTY_BYTE"]] * (CONST["HUD_BAR_W"] - level))

    def test_it_stays_until_a_key_and_then_the_grid_is_back(self):
        waiting, cars, screen = self.later
        self.assertEqual(waiting, CONST["WAIT_RESULT"])
        self.assertEqual(screen, self.shown)
        self.assertEqual([vars(c) for c in cars], [vars(c) for c in self.last])
        self.assertEqual(self.menu, CONST["WAIT_STRATEGY"])
        waiting, cars, screen = self.back
        self.assertEqual(waiting, CONST["WAIT_PRESS"])
        self.assertTrue(all(c.lap == 0 and c.place == 0 and c.stops == 0 for c in cars))
        title = CONST["HUD_TITLE_Y"], CONST["HUD_TITLE_Y"] + CONST["HUD_TEXT_H"]     # it takes turns
        for y in range(200):
            if not title[0] <= y < title[1]:
                self.assertEqual(screen[y], self.grid[y], f"leftovers of the result on line {y}")
        self.assertEqual(self.held, [CONST["WAIT_RESULT_RELEASE"], CONST["WAIT_RESULT"]])

    def test_long_gaps_laps_down_and_no_lap(self):
        order, screen = self.made
        rows = [self.row(screen, place, car == 0) for place, car in enumerate(order)]
        self.assertEqual(rows[0]["GAP"], zeros("1:00.0"))
        self.assertEqual(rows[1]["GAP"], "+99.9")
        self.assertEqual(rows[2]["BEST"], "-")
        self.assertEqual([rows[k]["BEST"] for k in (0, 1, 3)], [zeros(v) for v in ("8.0!", "8.0!", "8.1")])
        self.assertEqual(rows[3]["GAP"], "+2 LAP")

    def test_who_does_not_stop_is_behind(self):
        records, cars, screen = self.unstopped
        self.assertEqual(cars[0].stops, 0)
        self.assertEqual(self.order_of(cars)[-1], 0)
        row = self.row(screen, CARS - 1, True)
        self.assertEqual((row["NAME"], row["GAP"], row["TYRE"], row["PIT"]), ("YOU", zeros("NO PIT"), "SMH"[cars[0].tyre], "-"))
        self.assertEqual(read_text(screen, CONST["RES_PITTIME_X"], CONST["RES_PIT_Y"], 5), "-")
        self.assertEqual(read_text(screen, CONST["RES_GAINED_X"], CONST["RES_GRID_Y"], 1), zeros("0"))


@unittest.skipUnless(HEADLESS.exists() and ROMS.exists(), "BluePixel headless not found")
class Strategy(unittest.TestCase):
    """The screen before a race."""
    UP, DOWN, LEFT, RIGHT, SPACE = (0, 0xFE), (0, 0xFB), (1, 0xFE), (0, 0xFD), (5, 0x7F)

    @classmethod
    def setUpClass(cls):
        from bluepixel_adapter import BluePixel
        with BluePixel(HEADLESS, ROMS) as emu:
            emu.load(PROJECT / "build/liftandcoast.dsk", PROJECT / "build/obj/liftandcoast.noi")
            emu.run(150)
            emu.call("input.text", {"text": 'run"liftandc\n'})
            for _ in range(1500):
                emu.run(1)
                if emu.read("waiting", 1)[0] == CONST["WAIT_STRATEGY"]:
                    break
            emu.run(20)
            def screen():
                return [emu.read(0xC000 + (y & 7) * 0x800 + (y >> 3) * 80, 80) for y in range(200)]
            def byte(name):
                return emu.read(name, 1)[0]
            def state():
                return tuple(byte(n) for n in ("waiting", "menu_row", "circuit_number", "tyre_choice", "aero_choice"))
            def picks():
                return list(emu.read("rival_picks", CARS * CONST["PICK_SIZE"]))[CONST["PICK_SIZE"]:]
            def cars():
                raw = emu.read("cars", CARS * SIZE)
                return [Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(CARS)]
            def tap(key):
                press(emu, *key)
                emu.run(12)
                return state(), screen()
            cls.tables = dict(bars=list(emu.read("tyre_bars", 6)),
                              aero=[signed(v) for v in emu.read("aero_table", 6)])
            cls.first = (state(), screen(), picks())
            first = emu.save()
            cls.rows = [tap(k)[0][1] for k in (cls.DOWN, cls.DOWN, cls.DOWN, cls.UP, cls.UP)]
            emu.restore(first)
            cls.circuits, cls.asphalts = [], []
            for key in [cls.RIGHT] * len(CIRCUITS) + [cls.LEFT]:
                cls.circuits.append(tap(key))
                cls.asphalts.append(byte("asphalt"))
            cls.same_picks = picks()
            emu.restore(first)
            tap(cls.DOWN)
            cls.tyres = [tap(cls.RIGHT) for _ in range(3)] + [tap(cls.LEFT)]
            tap(cls.DOWN)
            cls.aeros = [tap(cls.RIGHT) for _ in range(3)] + [tap(cls.LEFT)]
            emu.restore(first)
            emu.key(*cls.RIGHT, True)               # held: one change
            emu.run(60)
            emu.key(*cls.RIGHT, False)
            emu.run(12)
            cls.held_change = state()
            # Choose and go to the grid with the key held.
            emu.restore(first)
            for key in (cls.RIGHT, cls.DOWN, cls.RIGHT, cls.DOWN, cls.LEFT):
                tap(key)
            cls.chosen = (state(), picks())
            emu.key(*cls.SPACE, True)
            emu.run(80)
            cls.held_space = byte("waiting")
            emu.key(*cls.SPACE, False)
            emu.run(60)
            cls.grid = (state(), cars(), byte("line_x"))
            # The shortcuts of the grid: another circuit and back, tyres, aero.
            grid = emu.save()
            cls.shortcuts = []
            for key in (cls.RIGHT, cls.LEFT, cls.UP, cls.DOWN, cls.DOWN, (8, 0xDF)):
                press(emu, *key)
                emu.run(60)
                cls.shortcuts.append((state(), cars(), picks()))
            emu.restore(grid)
            # Every race, new lots for the rivals, and what is shown is what they carry.
            cls.races = []
            for _ in range(5):
                press(emu, 5, 0x7F, 6)
                emu.write("race_laps", 1)
                for _ in range(600):
                    emu.run(10)
                    if byte("waiting") == CONST["WAIT_RESULT"]:
                        break
                press(emu, 5, 0x7F, 6)
                emu.run(60)
                shown, lots = (state(), screen()), picks()
                press(emu, *cls.SPACE, 6)
                emu.run(60)
                cls.races.append((shown, lots, cars()))

    def row(self, screen, state, row, x, cells, line=0):
        ground = CONST["PANEL_LINE"] if state[1] == row else 0
        y = CONST["MENU_ROW_Y"] + row * CONST["MENU_ROW_H"] + line
        return read_text(screen, x, y, cells, ground)

    def bar(self, screen, row, x, width):
        y = CONST["MENU_ROW_Y"] + row * CONST["MENU_ROW_H"] + CONST["MENU_LINE2"] + 3
        part = list(screen[y][x:x + width])
        level = part.count(CONST["FUEL_BYTE"])
        self.assertEqual(part, [CONST["FUEL_BYTE"]] * level + [CONST["FUEL_EMPTY_BYTE"]] * (width - level))
        return level

    def test_the_circuit_shows_its_wear(self):
        x, width = CONST["MENU_WEAR_BAR_X"], 6
        for (state, screen), asphalt in [(self.first[:2], CIRCUITS[0].asphalt)] + [
                (shot, level) for shot, level in zip(self.circuits, self.asphalts)]:
            circuit = CIRCUITS[state[2]]
            self.assertEqual(asphalt, circuit.asphalt, circuit.name)
            self.assertEqual(self.row(screen, state, 0, CONST["MENU_WEAR_X"], 4, CONST["MENU_LINE2"]), "WEAR")
            self.assertEqual(self.bar(screen, 0, x, width), 2 * (circuit.asphalt + 1), circuit.name)

    def rivals(self, screen):
        out = []
        for c in range(1, CARS):
            y = CONST["MENU_RIVAL_Y"] + (c - 1) * 10
            out.append(tuple(read_text(screen, x, y, n) for x, n in
                             ((CONST["MENU_NAME_X"] + 4, 6), (CONST["MENU_RTYRE_X"], 1), (CONST["MENU_RAERO_X"], 1))))
        return out

    def want_rivals(self, lots):
        size = CONST["PICK_SIZE"]
        return [(name, "SMH"[lots[k * size]], "SMC"[lots[k * size + CONST["PICK_AERO"]]])
                for k, name in enumerate(("BLUE", "CYAN", "YELLOW"))]

    def test_the_game_starts_here(self):
        state, screen, lots = self.first
        self.assertEqual(state, (CONST["WAIT_STRATEGY"], 0, 0, CONST["TYRE_M"], CONST["AERO_M"]))
        self.assertEqual(read_text(screen, 27, 4, 13), "RACE STRATEGY")
        self.assertEqual(read_text(screen, 23, 189, 17), "SPACE TO THE GRID")
        self.assertEqual(self.rivals(screen), self.want_rivals(lots))

    def test_up_and_down_move_the_cursor_round(self):
        self.assertEqual(self.rows, [1, 2, 0, 2, 1])

    def test_left_and_right_change_the_circuit(self):
        want = [(k + 1) % len(CIRCUITS) for k in range(len(CIRCUITS))] + [len(CIRCUITS) - 1]
        for (state, screen), number in zip(self.circuits, want):
            self.assertEqual(state[2], number)
            name = self.row(screen, state, 0, CONST["MENU_VALUE_X"], 13)
            self.assertEqual(name.strip(), zeros(CIRCUITS[number].name))
            self.assertEqual(self.row(screen, state, 0, CONST["MENU_LAPS_X"], 2, CONST["MENU_LINE2"]),
                             zeros(str(CIRCUITS[number].laps)))
        self.assertEqual(self.same_picks, self.first[2], "the lots do not change with the circuit")

    def test_tyres_and_their_bars(self):
        for (state, screen), tyre in zip(self.tyres, (2, 0, 1, 0)):
            self.assertEqual(state[3], tyre)
            self.assertEqual(self.row(screen, state, 1, CONST["MENU_VALUE_X"], 8), ("SOFT", "MEDIUM", "HARD")[tyre])
            self.assertEqual(self.bar(screen, 1, CONST["MENU_BAR1_X"], 6), self.tables["bars"][tyre])
            self.assertEqual(self.bar(screen, 1, CONST["MENU_BAR2_X"], 6), self.tables["bars"][3 + tyre])

    def check_map(self, screen, state, number):
        """The band of the circuit has its map, and nothing else where the maps go."""
        ground = CONST["PANEL_LINE"] if state[1] == 0 else 0
        left, top = CONST["MENU_MAP_X"], CONST["MENU_ROW_Y"] - 2
        want = [[ground] * (80 - left) for _ in range(CONST["MENU_BAND_H"])]
        for x, y, w, h, _ in CIRCUITS[number].map_boxes():
            for line in range(y, y + h):
                want[line - top][x - left:x - left + w] = [CONST["TEXT_BYTE"]] * w
        self.assertEqual([list(screen[top + n][left:80]) for n in range(len(want))], want, number)

    def test_the_circuit_shows_its_shape(self):
        for state, screen in [self.first[:2]] + self.circuits:
            self.check_map(screen, state, state[2])
        state, screen = self.tyres[0]                        # without the cursor too
        self.check_map(screen, state, state[2])

    def test_the_tyre_shows_its_icon(self):
        x, w = CONST["MENU_ICON_X"], CONST["MENU_ICON_W"]
        y = CONST["MENU_ROW_Y"] + CONST["MENU_ROW_H"] - 1
        grounds = [gen_tyres.pen_of(CONST[n]) for n in ("GRASS_BYTE", "PANEL_LINE")]
        shown = [(state, screen) for state, screen in self.tyres] + [self.first[:2], self.aeros[0]]
        self.assertEqual({(s[3], s[1] == 1) for s, _ in shown} >= {(0, True), (1, True), (2, True), (1, False)}, True)
        for state, screen in shown:
            want = gen_tyres.icon("SMH"[state[3]], grounds[state[1] == 1])
            self.assertEqual([b for n in range(CONST["MENU_ICON_H"]) for b in screen[y + n][x:x + w]], want,
                             (state[3], state[1]))

    def test_every_value_fits_its_bar(self):
        for k in range(3):
            speed, corner = self.tables["aero"][2 * k:2 * k + 2]
            for level, width in ((self.tables["bars"][k], 6), (self.tables["bars"][3 + k], 6),
                                 (CONST["SPEED_SCALE"] + speed, 2 * CONST["SPEED_SCALE"] - 1),
                                 (CONST["CORNER_SCALE"] + corner, 2 * CONST["CORNER_SCALE"] - 1)):
                self.assertTrue(0 <= level <= width, (k, level, width))

    def test_aerodynamics_and_their_bars(self):
        for (state, screen), aero in zip(self.aeros, (2, 0, 1, 0)):
            self.assertEqual(state[4], aero)
            self.assertEqual(self.row(screen, state, 2, CONST["MENU_VALUE_X"], 11),
                             ("STRAIGHTS", "MIDDLE", "CORNERS")[aero])
            speed, corner = self.tables["aero"][2 * aero:2 * aero + 2]
            self.assertEqual(self.bar(screen, 2, CONST["MENU_BAR1_X"], 2 * CONST["SPEED_SCALE"] - 1),
                             CONST["SPEED_SCALE"] + speed)
            self.assertEqual(self.bar(screen, 2, CONST["MENU_BAR2_X"], 2 * CONST["CORNER_SCALE"] - 1),
                             CONST["CORNER_SCALE"] + corner)

    def test_a_held_key_acts_once(self):
        self.assertEqual(self.held_change[2], 1)

    def test_space_goes_to_the_grid_with_what_was_chosen(self):
        (_, _, circuit, tyre, aero), lots = self.chosen
        self.assertEqual((circuit, tyre, aero), (1, CONST["TYRE_H"], CONST["AERO_S"]))
        self.assertEqual(self.held_space, CONST["WAIT_RELEASE"], "the same press does not start the race")
        state, cars, line = self.grid
        self.assertEqual(state[0], CONST["WAIT_PRESS"])
        self.assertEqual(line, CIRCUITS[1].line_x)
        self.assertEqual((cars[0].tyre, cars[0].aero), (tyre, aero))
        self.carry(cars, lots)

    def test_the_shortcuts_of_the_grid_keep_the_lots(self):
        self.assertEqual([s[0][2] for s in self.shortcuts][:2], [2, 1], "the circuit changes")
        self.assertGreater(len({(s[0][3], s[0][4]) for s in self.shortcuts}), 2, "tyres and aero change")
        for state, cars, lots in self.shortcuts:
            self.assertEqual(state[0], CONST["WAIT_PRESS"])
            self.assertEqual(lots, self.chosen[1])
            self.assertEqual((cars[0].tyre, cars[0].aero), state[3:5])
            self.carry(cars, lots)

    def carry(self, cars, lots):
        size = CONST["PICK_SIZE"]
        for k, car in enumerate(cars[1:]):
            tyre, lap, after, aero = lots[k * size:(k + 1) * size]
            if after == tyre:                               # a race takes two compounds
                after = (after + 1) % 3
            self.assertEqual([car.tyre, car.pit_lap, car.next, car.aero], [tyre, lap, after, aero], f"rival {k + 1}")

    def test_it_comes_back_after_each_race_with_new_lots(self):
        for (state, screen), lots, cars in self.races:
            self.assertEqual(state[0], CONST["WAIT_STRATEGY"])
            self.assertEqual(state[1], 0)
            self.assertEqual(self.rivals(screen), self.want_rivals(lots))
            self.carry(cars, lots)
        self.assertGreater(len({tuple(lots) for _, lots, _ in self.races}), 3)


if __name__ == "__main__":
    unittest.main()
