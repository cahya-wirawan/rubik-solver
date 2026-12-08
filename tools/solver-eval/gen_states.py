"""Seeded benchmark corpus from the project's oracle: <label>\t<facelets> per line.

Usage: python3 tools/solver-eval/gen_states.py > states.tsv
States: solved, the 18 single moves, the oracle's fixture sequences (including the
superflip), and 1,000 scrambles of 100 random moves (seed 20270104). Random-move scrambles
are not exactly uniform; the uniform sampler arrives with randomState in S1.
"""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "oracle"))
import rubik_oracle as o
rng = random.Random(20270104)
rows = [("solved", o.SOLVED)]
rows += [("move:" + m, o.apply_moves(o.SOLVED, m)) for m in o.ALL_MOVES]
rows += [("seq:" + str(i), o.apply_moves(o.SOLVED, s)) for i, s in enumerate(o.FIXTURE_SEQUENCES)]
for i in range(1000):
    rows.append(("random:%d" % i, o.apply_moves(o.SOLVED, " ".join(rng.choice(o.ALL_MOVES) for _ in range(100)))))
for label, f in rows:
    print(label + "\t" + f)
