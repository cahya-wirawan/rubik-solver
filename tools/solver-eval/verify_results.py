"""Replay every benchmark solution with the project's oracle and summarise.

Usage: python3 tools/solver-eval/verify_results.py states.tsv results.tsv
Exit status 1 if any solution fails to replay to the solved state.
"""
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "oracle"))
import rubik_oracle as o  # noqa: E402

STATES, RESULTS = sys.argv[1], sys.argv[2]

states = dict(line.rstrip("\n").split("\t", 1) for line in open(STATES))
by_len = {}
bad = []
for line in open(RESULTS):
    label, max_len, micros, solution = (line.rstrip("\n").split("\t") + [""])[:4]
    if solution.startswith("Error"):
        bad.append((label, max_len, solution))
        continue
    if not o.verify(states[label], solution):
        bad.append((label, max_len, "replay mismatch: " + solution))
        continue
    by_len.setdefault(max_len, []).append((label, int(micros), len(solution.split())))

def pct(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(round(p / 100 * (len(values) - 1))))]

for max_len, rows in sorted(by_len.items()):
    rnd = [r for r in rows if r[0].startswith("random:")]
    times = [r[1] for r in rnd]
    lengths = [r[2] for r in rnd]
    print("max_len={}: {} verified ({} random)".format(max_len, len(rows), len(rnd)))
    print("  random-state time us: p50={} p95={} p99={} max={}".format(
        pct(times, 50), pct(times, 95), pct(times, 99), max(times)))
    print("  random-state HTM: mean={:.2f} p50={} p95={} max={}".format(
        statistics.mean(lengths), pct(lengths, 50), pct(lengths, 95), max(lengths)))
    for r in rows:
        if r[0].startswith("seq:") or r[0] == "solved":
            print("  {}: {} us, {} moves".format(*r))
print("failures:", len(bad))
for b in bad[:20]:
    print("  ", b)
sys.exit(1 if bad else 0)
