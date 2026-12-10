"""Desktop solver corpus check (S1-05): solve the benchmark corpus with the core CLI and replay
every solution with the independent oracle.

Usage: python3 scripts/solve_corpus.py path/to/rubik [--budget-ms 2000] [--max-length 21]

The corpus is the one tools/solver-eval/gen_states.py builds for D-003: solved, the 18 single
moves, the oracle's fixture sequences (including the superflip), and 1,000 scrambles of 100
random moves (seed 20270104). Prints time and length statistics and exits 1 if any state is not
solved (outcome other than ok) or a solution fails the oracle's replay.
"""
import argparse
import random
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "oracle"))
import rubik_oracle as o  # noqa: E402

SEED = 20270104


def corpus():
    rng = random.Random(SEED)
    rows = [("solved", o.SOLVED)]
    rows += [("move:" + m, o.apply_moves(o.SOLVED, m)) for m in o.ALL_MOVES]
    rows += [("seq:" + str(i), o.apply_moves(o.SOLVED, s)) for i, s in enumerate(o.FIXTURE_SEQUENCES)]
    for i in range(1000):
        scramble = " ".join(rng.choice(o.ALL_MOVES) for _ in range(100))
        rows.append(("random:%d" % i, o.apply_moves(o.SOLVED, scramble)))
    return rows


def pct(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(round(p / 100 * (len(values) - 1))))]


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("cli", help="path to the rubik CLI (a Release build)")
    parser.add_argument("--budget-ms", type=int, default=2000)
    parser.add_argument("--max-length", type=int, default=21)
    args = parser.parse_args()

    rows = corpus()
    states = dict(rows)
    stdin = "".join("{}\t{}\n".format(label, f) for label, f in rows)
    proc = subprocess.run(
        [args.cli, "solve-batch", "--budget-ms", str(args.budget_ms), "--max-length", str(args.max_length)],
        input=stdin, capture_output=True, text=True)
    sys.stderr.write(proc.stderr)

    results = [line.split("\t") for line in proc.stdout.splitlines()]
    bad = []
    timed = []
    if len(results) != len(rows):
        bad.append(("corpus", "expected {} results, got {}".format(len(rows), len(results))))
    for fields in results:
        label, outcome, micros, moves = (fields + ["", "", ""])[:4]
        if outcome != "ok":
            bad.append((label, outcome))
            continue
        if not o.verify(states[label], moves):
            bad.append((label, "oracle replay mismatch: " + moves))
            continue
        length = len(moves.split())
        if length > args.max_length:
            bad.append((label, "{} moves > {}".format(length, args.max_length)))
            continue
        timed.append((label, int(micros), length))

    rnd = [r for r in timed if r[0].startswith("random:")]
    print("budget {} ms, max length {}: {} of {} states ok and verified by the oracle".format(
        args.budget_ms, args.max_length, len(timed), len(rows)))
    if rnd:
        times = [r[1] / 1000 for r in rnd]
        lengths = [r[2] for r in rnd]
        print("  random states ({}), time ms: p50={:.2f} p95={:.2f} p99={:.2f} max={:.2f}".format(
            len(rnd), pct(times, 50), pct(times, 95), pct(times, 99), max(times)))
        print("  random states, HTM: mean={:.2f} p50={} p95={} max={}".format(
            statistics.mean(lengths), pct(lengths, 50), pct(lengths, 95), max(lengths)))
    for label, micros, length in timed:
        if not label.startswith("random:") and not label.startswith("move:"):
            print("  {}: {:.2f} ms, {} moves".format(label, micros / 1000, length))
    print("failures:", len(bad))
    for b in bad[:20]:
        print("  ", b)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
