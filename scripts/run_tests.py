#!/usr/bin/env python3
"""Runs the suite with each test class in its own process, as many at once as there are cores.

    ../../bin/glasnost build && scripts/run_tests.py [-j N] [class ...]

The tests only read build/ and each starts its own emulator, so classes do not share state.
The longest classes of the last run go first. Prints the output of the classes that fail, and
fails too when a class runs fewer tests than it has or skips any.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
import unittest
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
TIMES = PROJECT / "build/test_times.json"


def classes():
    """Name of each test class and how many tests it has."""
    sys.path.insert(0, str(PROJECT))
    found, stack = Counter(), [unittest.defaultTestLoader.loadTestsFromName("tests.test_circuit")]
    while stack:
        item = stack.pop()
        if isinstance(item, unittest.TestSuite):
            stack.extend(item)
        else:
            found[type(item).__name__] += 1
    return found


def run(name):
    start = time.monotonic()
    done = subprocess.run([sys.executable, "-m", "unittest", f"tests.test_circuit.{name}"],
                          cwd=PROJECT, capture_output=True, text=True)
    return name, done.returncode, done.stderr + done.stdout, time.monotonic() - start


def verdict(code, output, expected):
    """Why a class did not pass, or None."""
    ran = re.search(r"^Ran (\d+) tests?", output, re.M)
    if code:
        return "failed"
    if not ran or int(ran[1]) != expected:
        return f"ran {ran[1] if ran else 'no'} tests of {expected}"
    if re.search(r"^OK \(.*skipped=", output, re.M):
        return "skipped tests"
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("classes", nargs="*")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count())
    args = parser.parse_args()
    known = classes()
    unknown = [n for n in args.classes if n not in known]
    if unknown:
        parser.error(f"no such test class: {' '.join(unknown)}")
    times = json.loads(TIMES.read_text()) if TIMES.exists() else {}
    names = sorted(args.classes or known, key=lambda n: -times.get(n, float("inf")))
    start, bad = time.monotonic(), []
    with ThreadPoolExecutor(args.jobs) as pool:
        for future in as_completed([pool.submit(run, n) for n in names]):
            name, code, output, seconds = future.result()
            why = verdict(code, output, known[name])
            times[name] = round(seconds, 1)
            print(f"{name:20} {known[name]:3} tests {seconds:6.1f} s  {why or 'ok'}", flush=True)
            if why:
                bad.append(name)
                print(output)
    if TIMES.parent.is_dir():
        TIMES.write_text(json.dumps(times, indent=1))
    print(f"{sum(known[n] for n in names)} tests in {time.monotonic() - start:.0f} s: "
          + (f"FAIL in {' '.join(bad)}" if bad else "OK"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
