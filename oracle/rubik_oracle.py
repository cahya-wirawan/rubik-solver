#!/usr/bin/env python3
"""Independent move and replay oracle for the 3x3x3 cube.

This is the reviewer for the C++ core (Implementation Plan §1, §4.1). It must not share a
method with the core: the core works with cubie permutations and orientations (TDD §6),
while this oracle models each of the 54 stickers as a point in 3D space and turns a face by
applying an exact integer rotation matrix to every sticker in that layer. Moves never use
cubies, permutation tables, or orientation sums.

For the cubie fixtures (`cubies`), the oracle reads cubie coordinates off the stickers
geometrically: the stickers of a piece are those whose 3D points lie at the same cubie
location, and the ordered slots of a position are taken from the faces named by the
position. It has no facelet index tables, unlike the core.

Conventions (TDD §6):
- Facelet strings have 54 symbols in face order U R F D L B, nine per face, row-major from
  the top-left as seen from outside the face.
- Which neighbour sits at the top and right of each face's image is fixed by FACE_FRAMES.
- A move is a face and a number of clockwise quarter-turns as seen from outside that face,
  written R, R2, R'.

Usage:
    python3 oracle/rubik_oracle.py apply "R U R' U'"           facelets after the moves
    python3 oracle/rubik_oracle.py apply "R U" --from FACELETS
    python3 oracle/rubik_oracle.py verify FACELETS "MOVES" [--target FACELETS]
    python3 oracle/rubik_oracle.py cubies FACELETS             cp co ep eo of the facelets
    python3 oracle/rubik_oracle.py fixtures                    golden fixture file to stdout
    python3 oracle/rubik_oracle.py cubie-fixtures              cubie fixture file to stdout
    python3 oracle/rubik_oracle.py validation-fixtures         validation fixture file to stdout
    python3 oracle/rubik_oracle.py corpus                      solver corpus file to stdout

Standard library only. Python 3.9 or later.
"""

import argparse
import random
import sys

FACES = "URFDLB"
SOLVED = "".join(face * 9 for face in FACES)

# Axes: x points to R, y points to U, z points to F.
# For each face: outward normal, direction of the image's top edge, direction of its right edge.
FACE_FRAMES = {
    "U": ((0, 1, 0), (0, 0, -1), (1, 0, 0)),  # top towards B, right towards R
    "R": ((1, 0, 0), (0, 1, 0), (0, 0, -1)),  # top towards U, right towards B
    "F": ((0, 0, 1), (0, 1, 0), (1, 0, 0)),  # top towards U, right towards R
    "D": ((0, -1, 0), (0, 0, 1), (1, 0, 0)),  # top towards F, right towards R
    "L": ((-1, 0, 0), (0, 1, 0), (0, 0, 1)),  # top towards U, right towards F
    "B": ((0, 0, -1), (0, 1, 0), (-1, 0, 0)),  # top towards U, right towards L
}

MOVE_SUFFIX = {1: "", 2: "2", 3: "'"}
ALL_MOVES = [face + MOVE_SUFFIX[turns] for face in FACES for turns in (1, 2, 3)]
MAX_TOKENS = 200  # TDD §6 notation grammar version 1


class OracleError(ValueError):
    pass


def _add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def _scale(v, k):
    return (v[0] * k, v[1] * k, v[2] * k)


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _sticker(face, index):
    """Return (position, normal) of facelet `index` (0-8) on `face`.

    The position is the centre of the sticker's cubie, with coordinates in {-1, 0, 1}.
    """
    normal, up, right = FACE_FRAMES[face]
    row, col = divmod(index, 3)
    position = _add(normal, _add(_scale(right, col - 1), _scale(up, 1 - row)))
    return position, normal


STICKERS = [_sticker(face, i) for face in FACES for i in range(9)]
STICKER_INDEX = {sticker: i for i, sticker in enumerate(STICKERS)}


def _rotate_clockwise(v, axis):
    """Rotate v by 90 degrees clockwise as seen from the tip of the unit vector `axis`.

    Rodrigues' formula with angle -90 degrees: v' = -(axis x v) + axis (axis . v). Exact in
    integers.
    """
    return _add(_scale(_cross(axis, v), -1), _scale(axis, _dot(axis, v)))


def _quarter_turn_permutation(face):
    """perm[i] = index of the facelet that sticker i moves to under one clockwise turn."""
    axis = FACE_FRAMES[face][0]
    perm = []
    for position, normal in STICKERS:
        if _dot(position, axis) == 1:
            moved = (_rotate_clockwise(position, axis), _rotate_clockwise(normal, axis))
            perm.append(STICKER_INDEX[moved])
        else:
            perm.append(STICKER_INDEX[(position, normal)])
    return perm


QUARTER_TURNS = {face: _quarter_turn_permutation(face) for face in FACES}


def parse_moves(text):
    """Parse notation grammar version 1 into a list of (face, quarter_turns)."""
    text = text.replace("′", "'").replace("’", "'")
    tokens = text.split()
    if len(tokens) > MAX_TOKENS:
        raise OracleError("more than {} tokens".format(MAX_TOKENS))
    moves = []
    for token in tokens:
        if len(token) == 1 and token in FACES:
            moves.append((token, 1))
        elif len(token) == 2 and token[0] in FACES and token[1] == "2":
            moves.append((token[0], 2))
        elif len(token) == 2 and token[0] in FACES and token[1] == "'":
            moves.append((token[0], 3))
        else:
            raise OracleError("unsupported token {!r}".format(token))
    return moves


def check_facelets(facelets):
    if len(facelets) != 54 or any(c not in FACES for c in facelets):
        raise OracleError("expected 54 symbols from {}".format(FACES))


def apply_move(facelets, face, quarter_turns):
    perm = QUARTER_TURNS[face]
    for _ in range(quarter_turns % 4):
        moved = [""] * 54
        for source, target in enumerate(perm):
            moved[target] = facelets[source]
        facelets = "".join(moved)
    return facelets


def apply_moves(facelets, moves_text):
    check_facelets(facelets)
    for face, turns in parse_moves(moves_text):
        facelets = apply_move(facelets, face, turns)
    return facelets


# --- Cubie coordinates, read geometrically (fixtures for the core's cubie model) ------------

# Position names and their order are fixed by TDD §6. A name lists the position's faces in
# slot order; a piece is named by the colours it shows in the solved cube, in the same order.
CORNER_NAMES = "URF UFL ULB UBR DFR DLF DBL DRB".split()
EDGE_NAMES = "UR UF UL UB DR DF DL DB FR FL BL BR".split()


def _slot_facelets(name):
    """Facelet indices of the slots of the position `name`, found from 3D geometry."""
    location = (0, 0, 0)
    for face in name:
        location = _add(location, FACE_FRAMES[face][0])
    return [STICKER_INDEX[(location, FACE_FRAMES[face][0])] for face in name]


def _identify(colours, names):
    """(piece, orientation) for the colours seen at a position, or None if no piece fits.

    Orientation is the slot holding the piece's first colour (its U/D colour for corners, and
    0 or 1 for an edge read in or against its name's order); the other colours must follow in
    cyclic order, which rules out reflected corners.
    """
    n = len(colours)
    for piece, name in enumerate(names):
        for ori in range(n):
            if all(colours[(ori + k) % n] == name[k] for k in range(n)):
                return piece, ori
    return None


def cubies(facelets):
    """(cp, co, ep, eo) of a facelet string; a piece that fits no legal piece is None.

    Position i holds piece cp[i] with orientation co[i] (the "replaced by" form). Pieces are
    not checked for duplicates or orientation sums: that is validation, not reading.
    """
    check_facelets(facelets)
    result = []
    for names in (CORNER_NAMES, EDGE_NAMES):
        perm, ori = [], []
        for name in names:
            found = _identify([facelets[i] for i in _slot_facelets(name)], names)
            perm.append(found[0] if found else None)
            ori.append(found[1] if found else None)
        result += [perm, ori]
    return tuple(result)


def facelets_from_cubies(cp, co, ep, eo):
    """Facelet string of a cubie state: the geometric inverse of `cubies`.

    Each piece's colours are written into the slots of its position, starting at slot co[i]
    (or eo[i]) and following the position's slot order. Centres stay put. No legality check.
    """
    f = list(SOLVED)
    for names, perm, ori in ((CORNER_NAMES, cp, co), (EDGE_NAMES, ep, eo)):
        n = len(names[0])
        for position, name in enumerate(names):
            piece = names[perm[position]]
            slots = _slot_facelets(name)
            for k in range(n):
                f[slots[(ori[position] + k) % n]] = piece[k]
    return "".join(f)


def _parity(perm):
    seen, parity = [False] * len(perm), 0
    for start in range(len(perm)):
        length = 0
        while not seen[start]:
            seen[start], start, length = True, perm[start], length + 1
        parity ^= max(length - 1, 0) & 1
    return parity


def random_legal_cubies(rng):
    """A uniformly random legal cube state (TDD §12): permutations of equal parity, twist sum
    0 mod 3, flip sum even. Each of the 43,252,003,274,489,856,000 states is equally likely."""
    cp, ep = list(range(8)), list(range(12))
    rng.shuffle(cp)
    rng.shuffle(ep)
    if _parity(cp) != _parity(ep):
        ep[0], ep[1] = ep[1], ep[0]
    co = [rng.randrange(3) for _ in range(7)]
    co.append(-sum(co) % 3)
    eo = [rng.randrange(2) for _ in range(11)]
    eo.append(sum(eo) % 2)
    return cp, co, ep, eo


CUBIE_FIXTURE_SEED = 20261210
CUBIE_FIXTURE_SCRAMBLES = 30


def cubie_fixture_lines():
    rng = random.Random(CUBIE_FIXTURE_SEED)
    sequences = [""] + ALL_MOVES + FIXTURE_SEQUENCES
    sequences += [" ".join(rng.choice(ALL_MOVES) for _ in range(30)) for _ in range(CUBIE_FIXTURE_SCRAMBLES)]
    lines = [
        "# Golden cubie fixtures. Generated by `python3 oracle/rubik_oracle.py cubie-fixtures`;",
        "# do not edit by hand. Format 1: <moves><TAB><facelets><TAB><cp><TAB><co><TAB><ep><TAB><eo>.",
        "# Facelets are the solved cube after the moves (empty = solved), URFDLB order (TDD §6).",
        "# Position i holds piece cp[i] with orientation co[i]; positions and pieces are numbered",
        "# URF UFL ULB UBR DFR DLF DBL DRB and UR UF UL UB DR DF DL DB FR FL BL BR. Values are",
        "# comma-separated. The oracle reads them geometrically, not from index tables.",
        "# format 1",
    ]
    for moves in sequences:
        facelets = apply_moves(SOLVED, moves)
        fields = [moves, facelets] + [",".join(map(str, v)) for v in cubies(facelets)]
        lines.append("\t".join(fields))
    return lines


# --- Validation fixtures --------------------------------------------------------------------

# Each case edits stickers of the solved cube (by position name and slot, via geometry) and
# states the failure kinds TDD §6 requires, in the order the core reports them. The scrambled
# variant turns the whole edited cube with VALIDATION_SCRAMBLE: moves carry pieces around but
# keep every failure class.
VALIDATION_SCRAMBLE = "R U2 F' L D B2 R' U F2 D' L2 B U' R2 F"


def _swap(f, a, b):
    f[a], f[b] = f[b], f[a]


def _swap_slots(f, name_a, slot_a, name_b, slot_b):
    _swap(f, _slot_facelets(name_a)[slot_a], _slot_facelets(name_b)[slot_b])


def _rotate_corner(f, name):
    """Twist the corner at `name` clockwise in place: each sticker moves one slot on."""
    i = _slot_facelets(name)
    f[i[0]], f[i[1]], f[i[2]] = f[i[2]], f[i[0]], f[i[1]]


def _swap_pieces(f, name_a, name_b):
    for a, b in zip(_slot_facelets(name_a), _slot_facelets(name_b)):
        _swap(f, a, b)


def _edited(*edits):
    f = list(SOLVED)
    for edit in edits:
        edit[0](f, *edit[1:])
    return "".join(f)


def validation_cases():
    """(name, facelets, expected kinds) for each case; kinds "" means valid."""
    return [
        ("valid: solved", SOLVED, ""),
        ("valid: superflip", apply_moves(SOLVED, FIXTURE_SEQUENCES[2]), ""),
        ("valid: two flipped edges", _edited((_swap_slots, "UR", 0, "UR", 1), (_swap_slots, "UF", 0, "UF", 1)), ""),
        ("valid: two opposite twists", _edited((_rotate_corner, "URF"), (_rotate_corner, "UFL"), (_rotate_corner, "UFL")), ""),
        ("valid: three-cycle of edges", _edited((_swap_pieces, "UR", "UF"), (_swap_pieces, "UF", "UL")), ""),
        ("valid: two corner and two edge swaps", _edited((_swap_pieces, "URF", "UBR"), (_swap_pieces, "UR", "UL")), ""),
        ("wrong length: 53", SOLVED[:53], "wrong_length"),
        ("wrong length: 55", SOLVED + "U", "wrong_length"),
        ("unknown sticker", SOLVED[:10] + "X" + SOLVED[11:], "unknown_sticker,color_count"),
        ("wrong centres: U and F swapped", _edited((_swap, 4, 22)), "wrong_center,wrong_center"),
        ("colour count: one sticker repainted", "R" + SOLVED[1:], "color_count,color_count"),
        ("reflected corner", _edited((_swap_slots, "URF", 1, "URF", 2)), "unknown_piece"),
        ("unknown edge and duplicate edge", _edited((_swap_slots, "UR", 1, "DF", 0)), "unknown_piece,duplicate_piece"),
        ("repeated pieces", _edited((_swap_slots, "UR", 0, "DL", 0)), "duplicate_piece,duplicate_piece"),
        ("one flipped edge", _edited((_swap_slots, "UR", 0, "UR", 1)), "edge_flip"),
        ("one twisted corner", _edited((_rotate_corner, "URF")), "corner_twist"),
        ("flipped edge and twisted corner", _edited((_swap_slots, "FR", 0, "FR", 1), (_rotate_corner, "DBL")), "edge_flip,corner_twist"),
        ("two edges swapped", _edited((_swap_pieces, "UR", "UF")), "parity"),
        ("two corners swapped", _edited((_swap_pieces, "URF", "DRB")), "parity"),
    ]


def validation_fixture_lines():
    lines = [
        "# Validation fixtures (TDD §6, §11). Generated by `python3 oracle/rubik_oracle.py",
        "# validation-fixtures`; do not edit by hand. Format 1: <name><TAB><facelets><TAB><kinds>.",
        "# Kinds are the failures in the order the core reports them, comma-separated; empty means",
        "# valid. Each case appears as built on the solved cube and turned by the scramble",
        "# " + VALIDATION_SCRAMBLE + ".",
        "# format 1",
    ]
    for name, facelets, kinds in validation_cases():
        lines.append("\t".join([name, facelets, kinds]))
        if len(facelets) == 54 and all(c in FACES for c in facelets):
            lines.append("\t".join([name + " (scrambled)", apply_moves(facelets, VALIDATION_SCRAMBLE), kinds]))
    return lines


def verify(start, moves_text, target=SOLVED):
    """True if replaying `moves_text` from `start` reaches `target` exactly."""
    check_facelets(target)
    return apply_moves(start, moves_text) == target


# Sequences in the fixture file besides the 18 single moves. Each exercises something the
# single moves do not: inverses, order, commutation, and a whole-cube invariant.
FIXTURE_SEQUENCES = [
    "R U R' U'",
    "R U R' U' R' F R2 U' R' U' R U R' F'",  # T-permutation: swaps two corners and two edges
    "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2",  # superflip
    "F B' U D' L R'",
    "L2 R2 U2 D2 F2 B2",  # checkerboard
]


# --- Solver corpus (TDD §12) ----------------------------------------------------------------

CORPUS_SEED = 20261211
CORPUS_UNIFORM = 1000
_I8, _Z8, _I12, _Z12 = list(range(8)), [0] * 8, list(range(12)), [0] * 12

# Known difficult positions, as move sequences from solved. The superflip needs 20 HTM.
CORPUS_HARD_SEQUENCES = [
    ("superflip", FIXTURE_SEQUENCES[2]),
    ("superflip+fourspot", FIXTURE_SEQUENCES[2] + " F2 B2 U D' R2 L2 U D'"),
    ("checkerboard", FIXTURE_SEQUENCES[4]),
    ("cube-in-cube", "F L F U' R U F2 L2 U' L' B D' B' L2 U"),
    ("six-spot", "U D' R L' F B' U D'"),
    ("t-perm", FIXTURE_SEQUENCES[1]),
]

# Positions built from cubies: a single twist, flip, cycle or swap that no short sequence
# shows, and every piece misoriented at once.
CORPUS_HARD_CUBIES = [
    ("two-corners-twisted", ([0, 1, 2, 3, 4, 5, 6, 7], [1, 2, 0, 0, 0, 0, 0, 0], _I12, _Z12)),
    ("two-edges-flipped", (_I8, _Z8, _I12, [1, 1] + [0] * 10)),
    ("corner-3-cycle", ([1, 2, 0, 3, 4, 5, 6, 7], _Z8, _I12, _Z12)),
    ("edge-3-cycle", (_I8, _Z8, [1, 2, 0] + list(range(3, 12)), _Z12)),
    ("corner-and-edge-swap", ([1, 0, 2, 3, 4, 5, 6, 7], _Z8, [1, 0] + list(range(2, 12)), _Z12)),
    ("all-corners-twisted", (_I8, [1, 1, 1, 1, 2, 2, 2, 2], _I12, _Z12)),
    ("all-twisted-all-flipped", (_I8, [2, 2, 2, 2, 1, 1, 1, 1], _I12, [1] * 12)),
    ("opposite-pieces", ([6, 7, 4, 5, 2, 3, 0, 1], _Z8, [6, 7, 4, 5, 2, 3, 0, 1, 10, 11, 8, 9], _Z12)),
]

PHASE2_MOVES = ["U", "U2", "U'", "D", "D2", "D'", "R2", "L2", "F2", "B2"]


def corpus_lines():
    """The fixed, versioned solver corpus (TDD §12): uniform legal states, near-solved states,
    known difficult positions, and target-state cases, each measured as its own group."""
    rng = random.Random(CORPUS_SEED)
    rows = []
    for i in range(CORPUS_UNIFORM):
        rows.append(("uniform", "u{:04d}".format(i), facelets_from_cubies(*random_legal_cubies(rng)), ""))
    rows.append(("near", "solved", SOLVED, ""))
    rows += [("near", m, apply_moves(SOLVED, m), "") for m in ALL_MOVES]
    for i in range(40):
        moves = " ".join(rng.choice(ALL_MOVES) for _ in range(2 + i % 5))
        rows.append(("near", moves, apply_moves(SOLVED, moves), ""))
    rows += [("hard", name, apply_moves(SOLVED, moves), "") for name, moves in CORPUS_HARD_SEQUENCES]
    rows += [("hard", name, facelets_from_cubies(*c), "") for name, c in CORPUS_HARD_CUBIES]
    for i in range(20):
        moves = " ".join(rng.choice(PHASE2_MOVES) for _ in range(30))
        rows.append(("hard", "phase2-only-{:02d}".format(i), apply_moves(SOLVED, moves), ""))
    patterns = [apply_moves(SOLVED, m) for _, m in CORPUS_HARD_SEQUENCES]
    for i in range(20):
        start = facelets_from_cubies(*random_legal_cubies(rng))
        target = patterns[i % len(patterns)] if i < 12 else facelets_from_cubies(*random_legal_cubies(rng))
        rows.append(("target", "t{:02d}".format(i), start, target))
    rows.append(("target", "at-target", patterns[0], patterns[0]))
    lines = [
        "# Solver corpus (TDD §12). Generated by `python3 oracle/rubik_oracle.py corpus`; do not",
        "# edit by hand. Format 1: <group><TAB><label><TAB><facelets><TAB><target facelets, empty",
        "# = solved>. Groups are measured separately: uniform ({} uniformly sampled legal states,".format(CORPUS_UNIFORM),
        "# seed {}), near (solved and near-solved), hard (known difficult positions), target".format(CORPUS_SEED),
        "# (target-state solving). Every state is legal; the oracle builds them from cubies or moves.",
        "# format 1",
    ]
    lines += ["\t".join(row) for row in rows]
    return lines


# --- Invalid-state corpus (TDD §7.2, §10.1) --------------------------------------------------

FIX_CORPUS_SEED = 20261212
FIX_CORPUS_PER_KIND = 100


def is_legal(facelets):
    """Legal by TDD §6 steps 2-4, read through the oracle's own cubie reading. Assumes step 1
    (alphabet, centres) holds; a wrong colour count shows up as a missing or repeated piece."""
    cp, co, ep, eo = cubies(facelets)
    if None in cp + ep or sorted(cp) != _I8 or sorted(ep) != _I12:
        return False
    return sum(co) % 3 == 0 and sum(eo) % 2 == 0 and _parity(cp) == _parity(ep)


def rotate_face_grid(facelets, face, quarter_turns):
    """Turn the 3x3 grid of one face clockwise (as seen from outside) by quarter_turns, as a
    misoriented capture would: only that face's nine stickers move, the centre stays."""
    f = list(facelets)
    base = 9 * FACES.index(face)
    for _ in range(quarter_turns % 4):
        grid = f[base:base + 9]
        for r in range(3):
            for c in range(3):
                f[base + 3 * r + c] = grid[3 * (2 - c) + r]
    return "".join(f)


def fix_corpus_lines():
    """Invalid states derived from random legal states by one seeded error each: a sticker
    recolour, a swap of two stickers, or a face-grid rotation (TDD §7.2, §10.1). Mutations
    that leave the state legal or unchanged are skipped, so every row is invalid."""
    rng = random.Random(FIX_CORPUS_SEED)
    non_centres = [i for i in range(54) if i % 9 != 4]
    rows = []
    for kind in ("recolor", "swap", "rotate"):
        made = 0
        while made < FIX_CORPUS_PER_KIND:
            original = facelets_from_cubies(*random_legal_cubies(rng))
            f = list(original)
            if kind == "recolor":
                i = rng.choice(non_centres)
                f[i] = rng.choice([c for c in FACES if c != f[i]])
                edit = "recolor {} {}".format(i, f[i])
            elif kind == "swap":
                a, b = sorted(rng.sample(non_centres, 2))
                f[a], f[b] = f[b], f[a]
                edit = "swap {} {}".format(a, b)
            else:
                face, turns = rng.choice(FACES), rng.randrange(1, 4)
                f = list(rotate_face_grid(original, face, turns))
                edit = "rotate {} {}".format(face, turns)
            invalid = "".join(f)
            if invalid == original or is_legal(invalid):
                continue
            rows.append((kind, "{}{:03d}".format(kind, made), invalid, original, edit))
            made += 1
    lines = [
        "# Invalid-state corpus (TDD §7.2, §10.1). Generated by `python3 oracle/rubik_oracle.py",
        "# fix-corpus`; do not edit by hand. Format 1: <kind><TAB><label><TAB><invalid facelets>",
        "# <TAB><original legal facelets><TAB><seeded edit>. Each row is a uniformly random legal",
        "# state (seed {}) with one seeded error: recolor <index> <new colour>, swap <a> <b>,".format(FIX_CORPUS_SEED),
        "# or rotate <face> <clockwise quarter turns of that face's grid, seen from outside>.",
        "# format 1",
    ]
    lines += ["\t".join(row) for row in rows]
    return lines


def fixture_lines():
    lines = [
        "# Golden move fixtures. Generated by `python3 oracle/rubik_oracle.py fixtures`;",
        "# do not edit by hand. Format 1: <moves><TAB><facelets after applying them to the",
        "# solved cube>, facelets in URFDLB order (TDD §6).",
        "# format 1",
    ]
    for moves in ALL_MOVES + FIXTURE_SEQUENCES:
        lines.append("{}\t{}".format(moves, apply_moves(SOLVED, moves)))
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    p_apply = sub.add_parser("apply", help="apply moves and print the resulting facelets")
    p_apply.add_argument("moves")
    p_apply.add_argument("--from", dest="start", default=SOLVED, help="start facelets (default: solved)")
    p_verify = sub.add_parser("verify", help="exit 0 if the moves take START to TARGET")
    p_verify.add_argument("start")
    p_verify.add_argument("moves")
    p_verify.add_argument("--target", default=SOLVED, help="target facelets (default: solved)")
    p_cubies = sub.add_parser("cubies", help="print cp, co, ep, eo of FACELETS")
    p_cubies.add_argument("facelets")
    sub.add_parser("fixtures", help="print the golden fixture file")
    sub.add_parser("cubie-fixtures", help="print the cubie fixture file")
    sub.add_parser("validation-fixtures", help="print the validation fixture file")
    sub.add_parser("corpus", help="print the solver corpus file")
    sub.add_parser("fix-corpus", help="print the invalid-state corpus for guided fixes")
    args = parser.parse_args(argv)

    try:
        if args.command == "apply":
            print(apply_moves(args.start, args.moves))
        elif args.command == "verify":
            ok = verify(args.start, args.moves, args.target)
            print("ok" if ok else "mismatch")
            return 0 if ok else 1
        elif args.command == "cubies":
            for name, values in zip(("cp", "co", "ep", "eo"), cubies(args.facelets)):
                print(name, " ".join("?" if v is None else str(v) for v in values))
        elif args.command == "cubie-fixtures":
            print("\n".join(cubie_fixture_lines()))
        elif args.command == "validation-fixtures":
            print("\n".join(validation_fixture_lines()))
        elif args.command == "corpus":
            print("\n".join(corpus_lines()))
        elif args.command == "fix-corpus":
            print("\n".join(fix_corpus_lines()))
        else:
            print("\n".join(fixture_lines()))
    except OracleError as error:
        print("error: {}".format(error), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
