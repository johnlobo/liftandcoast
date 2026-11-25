#!/usr/bin/env python3
"""Bench of balance: whole races in BluePixel headless, per circuit, and what came out of them.

    python3 scripts/balance.py [races=10] [circuit numbers...]

The player (car 0) follows a fixed policy, to be compared with the rivals: it asks for the pit
on a lap that changes with each race, takes the tyres in NEXT_TYRES and keeps the push in
NORM unless it has fuel to spare or runs short (POLICY 'plan') or never touches it ('norm').
Prints one line per circuit and a summary; it also checks that no race has an overlap, a car
off the asphalt or a stuck race.
"""
import re
import sys
from collections import Counter
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "tests"))
sys.dont_write_bytecode = True
import test_circuit as t  # noqa: E402
from bluepixel_adapter import BluePixel  # noqa: E402

CONST, W, H, SIZE = t.CONST, t.W, t.H, t.SIZE
PIT_LAPS = (4, 5, 6, 7, 8)        # of the player, by race
NEXT_TYRES = (2, 0, 1)            # H, S, M
DOWN, RIGHT, LEFT, UP = (0, 0xFB), (0, 0xFD), (1, 0xFE), (0, 0xFE)


def tap(emu, key):
    """A key press the game sees as one: after it, a frame without the key. Returns the frames."""
    t.press(emu, *key)
    emu.run(3)
    return 7


def race(emu, number, k, policy, on):
    """One race; returns its outcome."""
    emu.run(5 * k + 3)                              # the moment of the start changes the race
    while emu.read("tyre_choice", 1)[0] != (0, 1, 2)[k % 3]:
        t.press(emu, *DOWN)
        emu.run(20)
    t.press(emu, 5, 0x7F, 6)
    circuit = t.CIRCUITS[number]
    planned, asked, order, passes = PIT_LAPS[k % len(PIT_LAPS)], False, None, 0
    bad, n = [0, 0], 0
    while n < 20000:
        emu.run(1)
        n += 1
        raw = emu.read("cars", t.CARS * SIZE)
        cars = [t.Car(raw[i * SIZE:(i + 1) * SIZE]) for i in range(t.CARS)]
        player = cars[0]
        if player.lap >= planned and not asked:
            asked = True
            for _ in range((NEXT_TYRES[k % 3] - CONST["TYRE_H"]) % CONST["TYRES"]):   # it starts at H
                n += tap(emu, UP)
            n += tap(emu, DOWN)
        if policy == "plan" and n % 10 == 0 and not player.place:
            norm = circuit.fuel / circuit.laps
            left = circuit.laps - player.lap + 1 - player.wp / len(circuit.nodes)
            spare = player.fuel - norm * 0.93 * max(.3, left)
            mode = emu.read("push_mode", 1)[0]
            want = 2 if spare > (250 if mode == 2 else 900) else 0 if spare < -500 else 1
            if want != mode:
                n += tap(emu, RIGHT if want > mode else LEFT)
        for i, a in enumerate(cars):
            if (a.x, a.y) not in on:
                on[a.x, a.y] = all(all(G[number][y][2 * a.x:2 * (a.x + W)]) for y in range(a.y, a.y + H))
            bad[0] += not on[a.x, a.y]
            bad[1] += sum(abs(a.x - b.x) < W and abs(a.y - b.y) < H for b in cars[:i])
        now = tuple(emu.read("order", t.CARS))
        passes += order is not None and now != order
        order = now
        if n > 1000 and all(c.place for c in cars):
            break
    stuck = n >= 20000
    result = {c.place: i for i, c in enumerate(cars)}
    return dict(cars=cars, winner=result.get(1), bad=bad, stuck=stuck, frames=n, passes=passes)


def main():
    races = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    numbers = [int(a) for a in sys.argv[2:]] or range(len(t.CIRCUITS))
    global G
    G = {k: t.ground(t.CIRCUITS[k]) for k in numbers}
    for number in numbers:
        circuit, on = t.CIRCUITS[number], {}
        with BluePixel(t.HEADLESS, t.ROMS) as emu:
            t.boot(emu)
            t.choose(emu, number)
            emu.run(60)
            out = []
            for k in range(races):
                out.append(race(emu, number, k, "norm", on))
                for _ in range(2500):
                    emu.run(1)
                    if emu.read("waiting", 1)[0] == CONST["WAIT_PRESS"]:
                        break
        wins = Counter(r["winner"] for r in out)
        places = [sum(r["cars"][c].place for r in out) / races for c in range(t.CARS)]
        dry = sum(c.fuel == 0 for r in out for c in r["cars"])
        stops = Counter(c.stops for r in out for c in r["cars"])
        print(f"{circuit.name:11s} frames {sum(r['frames'] for r in out) // races:5d}  "
              f"wins R/B/C/Y {[wins[i] for i in range(t.CARS)]}  place of the player {places[0]:.2f}  "
              f"mean place {[round(p, 1) for p in places]}  dry {dry:2d}/{races * t.CARS}  stops {dict(stops)}  "
              f"changes/race {sum(r['passes'] for r in out) // races}  "
              f"overlaps {sum(r['bad'][1] for r in out)} grass {sum(r['bad'][0] for r in out)} "
              f"stuck {sum(r['stuck'] for r in out)}", flush=True)


if __name__ == "__main__":
    main()
