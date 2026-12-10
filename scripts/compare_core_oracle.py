#!/usr/bin/env python3
"""Compare the core's move model with the independent oracle (S1-02, TDD §11).

From 200 seeded random states (oracle scrambles of 40 moves), apply each of the 18 moves and
one random 25-move sequence with both the core CLI (`rubik apply-batch`) and the oracle, and
require identical facelets: 3,800 cases. Exit status 1 on any mismatch.

Usage: python3 scripts/compare_core_oracle.py [path/to/rubik]   (default build/core/rubik)
"""
import random
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "oracle"))
import rubik_oracle as o  # noqa: E402

SEED = 20261211
STATES = 200


def cases():
    rng = random.Random(SEED)
    for _ in range(STATES):
        start = o.apply_moves(o.SOLVED, " ".join(rng.choice(o.ALL_MOVES) for _ in range(40)))
        for move in o.ALL_MOVES:
            yield start, move
        yield start, " ".join(rng.choice(o.ALL_MOVES) for _ in range(25))


def main():
    cli = sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "build" / "core" / "rubik")
    work = list(cases())
    stdin = "".join("{}\t{}\n".format(start, moves) for start, moves in work)
    run = subprocess.run([cli, "apply-batch"], input=stdin, capture_output=True, text=True)
    got = run.stdout.splitlines()
    if len(got) != len(work):
        print("core returned {} lines for {} cases: {}".format(len(got), len(work), run.stderr))
        return 1
    mismatches = [(s, m, g) for (s, m), g in zip(work, got) if g != o.apply_moves(s, m)]
    for start, moves, result in mismatches[:10]:
        print("MISMATCH from {} after {!r}: core {}".format(start, moves, result))
    print("core and oracle agree on {} of {} cases from {} random states".format(
        len(work) - len(mismatches), len(work), STATES))
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())
