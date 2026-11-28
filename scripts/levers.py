#!/usr/bin/env python3
"""Measures what each choice of the player is worth, on the built game.

    scripts/levers.py [races] [--only NAME ...] [--set symbol+offset=byte ...] [--jobs N]

Every variant drives the same races: the lots of the rivals and the random seed depend only on
the circuit and the number of the race, so the differences against `base` are paired. The
choices are written to memory, as the game itself would after the keys. --set changes a table
of the rules (tyre_grip, tyre_rate, aero_table, push_table) without building.

Columns: place (1 is best, 2.5 is fair; a race without a stop adds 4, behind the rest), wins, races
ended without fuel, mean lap on which it turns into the pit, and against base the places and the
seconds of race (negative is better), each with its standard error.

The rivals' lots and the seed are the same in every variant; the race itself drifts apart after
the first different decision. `push fuel` reads the exact fuel five times a second: it is the
ceiling of a player who watches the bar, not a typical one.
"""
import argparse
import os
import random
import re
import statistics
import sys
from multiprocessing import Pool
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "tests"))
import test_circuit as t  # noqa: E402
from bluepixel_adapter import BluePixel  # noqa: E402

C = t.CONST
STEP, LIMIT = 10, 20000             # screen frames between looks, and at most
FAST_STEP = 5                       # without the wait a screen frame holds more of the race
SPACE = (5, 0x7F)
BASE = dict(tyre=1, next=2, aero=1, lap=6, push=1)      # M, then H, M, stop from lap 6, NORM
BY_CIRCUIT = 3
AERO_BY_CIRCUIT = (2, 0, 0, 2, 2)                        # LA U, SERPIENTE, OVALO, ZIGZAG, HORQUILLAS
AUTO = 3                                                 # push by the fuel left, see race
VARIANTS = {
    "base": {},
    "tyre S": dict(tyre=0), "tyre H": dict(tyre=2, next=1),
    "next S": dict(next=0),
    "aero S": dict(aero=0), "aero C": dict(aero=2),
    "stop 3": dict(lap=3), "stop 9": dict(lap=9),
    "push SAVE": dict(push=0), "push PUSH": dict(push=2), "push fuel": dict(push=AUTO),
}
# every start tyre, other tyre of the stop and lap of the stop: "S-H@3"
for _a in range(3):
    for _b in range(3):
        for _lap in () if _a == _b else (3, 6, 9):     # a race takes two compounds
            VARIANTS[f"{'SMH'[_a]}-{'SMH'[_b]}@{_lap}"] = dict(tyre=_a, next=_b, lap=_lap)
GRID = [n for n in VARIANTS if "@" in n]
# all the choices at once; aero S on the fast circuits, C on the others
VARIANTS["expert"] = dict(tyre=0, next=1, lap=3, push=AUTO, aero=BY_CIRCUIT)
VARIANTS["poor"] = dict(tyre=2, next=1, lap=9, push=1, aero=1)
LEVERS = [n for n in VARIANTS if n not in GRID]


def symbols():
    text = (PROJECT / "build/obj/liftandcoast.noi").read_text()
    return {name: int(value, 16) for name, value in re.findall(r"^DEF (\S+) (0x[0-9A-Fa-f]+)", text, re.M)}


def three(rng):
    return (0, 1, 2, 1)[rng.randrange(4)]               # as rival_three


def picks(rng):
    """Tyres, lap of the stop, next tyres and aerodynamics of a rival, as rivals_draw."""
    tyre = three(rng)
    return [tyre, C["PIT_FIRST"] + rng.randrange(4) + tyre, three(rng), three(rng)]


def race(emu, sym, number, k, choice, fast=True):
    """From the strategy screen to the end of a race. Returns place, seconds, dry, lap of the stop."""
    rng = random.Random(1000 * number + k)
    lots = [picks(rng) for _ in range(t.CARS - 1)]
    seed, frame = rng.randrange(1, 256), rng.randrange(256)
    while emu.read("waiting", 1)[0] != C["WAIT_STRATEGY"]:
        emu.run(2)
    emu.run(10)
    emu.write("tyre_choice", choice["tyre"])
    aero = AERO_BY_CIRCUIT[number] if choice["aero"] == BY_CIRCUIT else choice["aero"]
    emu.write("aero_choice", aero)
    for car, lot in enumerate(lots, 1):
        for i, value in enumerate(lot):
            emu.write(sym["rival_picks"] + car * C["PICK_SIZE"] + i, value)
    t.press(emu, *SPACE)
    while emu.read("waiting", 1)[0] != C["WAIT_PRESS"]:
        emu.run(2)
    emu.run(10)
    player = sym["cars"]
    emu.write(player + C["CAR_NEXT"], choice["next"])
    table = emu.read("push_table", 12)
    t.press(emu, *SPACE, 6)
    emu.write("rand", seed)
    emu.write("fwk_system_frame_count", frame)

    def push(mode):
        for i, name in enumerate(("CAR_PUSH", "CAR_BURN", "CAR_LIFT", "CAR_HARD")):
            emu.write(player + C[name], table[4 * mode + i])
        emu.write("push_mode", mode)

    mode = 1 if choice["push"] == AUTO else choice["push"]
    push(mode)
    emu.write(sym["no_wait"], int(fast))
    step = FAST_STEP if fast else STEP
    circuit = t.CIRCUITS[number]
    asked, finish, stopped = False, None, None
    for _ in range(0, LIMIT, step):
        emu.run(step)
        raw = emu.read("cars", t.CARS * t.SIZE)
        cars = [t.Car(raw[i * t.SIZE:(i + 1) * t.SIZE]) for i in range(t.CARS)]
        if not asked and cars[0].lap >= choice["lap"]:
            asked = True
            emu.write(player + C["CAR_BOX"], 1)
        if choice["push"] == AUTO and finish is None and cars[0].lap:
            # fuel left against laps left, as a player reads the bar
            spare = cars[0].fuel / circuit.fuel - (circuit.laps - cars[0].lap + .5) / circuit.laps
            want = 2 if spare > (.02 if mode == 2 else .07) else 0 if spare < -.03 else 1
            if want != mode:
                mode = want
                push(mode)
        if stopped is None and cars[0].pit:             # as it turns into the pit
            stopped = cars[0].lap
        if finish is None and cars[0].place:            # race_clock at the flag, of the player
            finish = int.from_bytes(bytes(emu.read(sym["results"] + C["RES_TIME"], 2)), "little")
        if all(car.place for car in cars):
            break
    else:
        raise RuntimeError(f"race not finished: circuit {number}, race {k}, {choice}")
    emu.write(sym["no_wait"], 0)
    me = cars[0]
    return me.place + (0 if me.stops else t.CARS), finish / 50, me.fuel == 0, stopped


def job(task):
    name, number, races, rules, fast = task
    choice = dict(BASE, **VARIANTS[name])
    sym = symbols()
    with BluePixel(t.HEADLESS, t.ROMS) as emu:
        t.boot(emu)
        for address, value in rules:
            symbol, _, offset = address.partition("+")
            emu.write(sym[symbol] + int(offset or 0), value & 0xFF)
        t.choose(emu, number)                          # on the grid, after the first strategy screen
        emu.run(40)
        emu.write("waiting", C["WAIT_RESULT"])        # as after a race: a key opens the strategy screen
        emu.run(10)
        t.press(emu, *SPACE)
        results = []
        for k in range(races):
            results.append(race(emu, sym, number, k, choice, fast))
            while emu.read("waiting", 1)[0] != C["WAIT_RESULT"]:
                emu.run(10)
            emu.run(10)
            t.press(emu, *SPACE)
    return name, number, results


def error(values):
    return statistics.stdev(values) / len(values) ** .5 if len(values) > 1 else 0.0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("races", nargs="?", type=int, default=12)
    parser.add_argument("--only", nargs="*", default=LEVERS)
    parser.add_argument("--grid", action="store_true", help="every strategy of tyres and stop")
    parser.add_argument("--set", nargs="*", default=[], dest="rules")
    parser.add_argument("--jobs", type=int, default=os.cpu_count())
    parser.add_argument("--screen", action="store_true", help="wait for the screen, as played: slower")
    args = parser.parse_args()
    rules = [(a, int(v, 0)) for a, v in (r.split("=") for r in args.rules)]
    names = ["base"] + [n for n in (GRID if args.grid else args.only) if n != "base"]
    circuits = range(len(t.CIRCUITS))
    tasks = [(n, c, args.races, rules, not args.screen) for n in names for c in circuits]
    with Pool(args.jobs) as pool:
        done = {(n, c): r for n, c, r in pool.map(job, tasks, chunksize=1)}
    base = [r for c in circuits for r in done["base", c]]
    print(f"{args.races} races a circuit, {len(base)} a variant; rules changed: {args.rules or 'none'}")
    print(f"{'variant':10} {'place':>5} {'wins':>5} {'dry':>4} {'stop':>5} {'places vs base':>15} {'seconds vs base':>16}   place by circuit")
    for name in names:
        runs = [r for c in circuits for r in done[name, c]]
        places = [a[0] - b[0] for a, b in zip(runs, base)]
        seconds = [a[1] - b[1] for a, b in zip(runs, base)]
        stops = [r[3] for r in runs if r[3] is not None]
        print(f"{name:10} {statistics.mean(r[0] for r in runs):5.2f} {sum(r[0] == 1 for r in runs):5}"
              f" {sum(r[2] for r in runs):4} {statistics.mean(stops) if stops else 0:5.1f} {statistics.mean(places):+7.2f} ±{error(places):.2f}"
              f" {statistics.mean(seconds):+8.1f} ±{error(seconds):.1f}   "
              + " ".join(f"{statistics.mean(r[0] for r in done[name, c]):.2f}" for c in circuits))


if __name__ == "__main__":
    main()
