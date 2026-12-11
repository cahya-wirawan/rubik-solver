"""Tests for the move oracle. Run with: python3 -m unittest discover -s oracle"""

import random
import subprocess
import sys
import unittest
from pathlib import Path

import rubik_oracle as o

ROOT = Path(__file__).resolve().parent.parent
FIXTURE_FILE = ROOT / "spec" / "fixtures" / "moves.txt"
CUBIE_FIXTURE_FILE = ROOT / "spec" / "fixtures" / "cubies.txt"
VALIDATION_FIXTURE_FILE = ROOT / "spec" / "fixtures" / "validation.txt"
CORPUS_FILE = ROOT / "spec" / "fixtures" / "solver-corpus.txt"
FIX_CORPUS_FILE = ROOT / "spec" / "fixtures" / "fix-corpus.txt"

# --- Independent source: Kociemba's cubie-level definitions --------------------------------
#
# Transcribed from Herbert Kociemba's reference solver (RubiksCube-TwophaseSolver, defs.py
# and cubie.py; see TDD §13), used here only as test data. They describe the six basic
# moves in the "replaced by" form: position i receives the piece cp[i] (or ep[i]) with
# orientation co[i] (or eo[i]). The oracle never uses these; agreeing with them is evidence
# that the oracle's geometry is right.

U1, U2, U3, U4, U5, U6, U7, U8, U9 = range(0, 9)
R1, R2, R3, R4, R5, R6, R7, R8, R9 = range(9, 18)
F1, F2, F3, F4, F5, F6, F7, F8, F9 = range(18, 27)
D1, D2, D3, D4, D5, D6, D7, D8, D9 = range(27, 36)
L1, L2, L3, L4, L5, L6, L7, L8, L9 = range(36, 45)
B1, B2, B3, B4, B5, B6, B7, B8, B9 = range(45, 54)

URF, UFL, ULB, UBR, DFR, DLF, DBL, DRB = range(8)
UR, UF, UL, UB, DR, DF, DL, DB, FR, FL, BL, BR = range(12)

CORNER_FACELET = [
    (U9, R1, F3), (U7, F1, L3), (U1, L1, B3), (U3, B1, R3),
    (D3, F9, R7), (D1, L9, F7), (D7, B9, L7), (D9, R9, B7),
]
EDGE_FACELET = [
    (U6, R2), (U8, F2), (U4, L2), (U2, B2), (D6, R8), (D2, F8),
    (D4, L8), (D8, B8), (F6, R4), (F4, L6), (B6, L4), (B4, R6),
]
CORNER_COLOR = [
    "URF", "UFL", "ULB", "UBR", "DFR", "DLF", "DBL", "DRB",
]
EDGE_COLOR = ["UR", "UF", "UL", "UB", "DR", "DF", "DL", "DB", "FR", "FL", "BL", "BR"]

KOCIEMBA_MOVES = {
    "U": ([UBR, URF, UFL, ULB, DFR, DLF, DBL, DRB], [0] * 8,
          [UB, UR, UF, UL, DR, DF, DL, DB, FR, FL, BL, BR], [0] * 12),
    "R": ([DFR, UFL, ULB, URF, DRB, DLF, DBL, UBR], [2, 0, 0, 1, 1, 0, 0, 2],
          [FR, UF, UL, UB, BR, DF, DL, DB, DR, FL, BL, UR], [0] * 12),
    "F": ([UFL, DLF, ULB, UBR, URF, DFR, DBL, DRB], [1, 2, 0, 0, 2, 1, 0, 0],
          [UR, FL, UL, UB, DR, FR, DL, DB, UF, DF, BL, BR], [0, 1, 0, 0, 0, 1, 0, 0, 1, 1, 0, 0]),
    "D": ([URF, UFL, ULB, UBR, DLF, DBL, DRB, DFR], [0] * 8,
          [UR, UF, UL, UB, DF, DL, DB, DR, FR, FL, BL, BR], [0] * 12),
    "L": ([URF, ULB, DBL, UBR, DFR, UFL, DLF, DRB], [0, 1, 2, 0, 0, 2, 1, 0],
          [UR, UF, BL, UB, DR, DF, FL, DB, FR, UL, DL, BR], [0] * 12),
    "B": ([URF, UFL, UBR, DRB, DFR, DLF, ULB, DBL], [0, 0, 1, 2, 0, 0, 2, 1],
          [UR, UF, UL, BR, DR, DF, DL, BL, FR, FL, UB, DB], [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 1, 1]),
}


def kociemba_facelets(cp, co, ep, eo):
    """Facelets of the cubie state (cp, co, ep, eo) using Kociemba's facelet mapping."""
    out = ["?"] * 54
    for face_index, face in enumerate(o.FACES):
        out[9 * face_index + 4] = face
    for i in range(8):
        for k in range(3):
            out[CORNER_FACELET[i][(k + co[i]) % 3]] = CORNER_COLOR[cp[i]][k]
    for i in range(12):
        for k in range(2):
            out[EDGE_FACELET[i][(k + eo[i]) % 2]] = EDGE_COLOR[ep[i]][k]
    return "".join(out)


# --- Tests ----------------------------------------------------------------------------------

class GoldenFixtures(unittest.TestCase):
    def test_u_turn_matches_tdd_section_6(self):
        expected = "UUUUUUUUU" "BBBRRRRRR" "RRRFFFFFF" "DDDDDDDDD" "FFFLLLLLL" "LLLBBBBBB"
        self.assertEqual(o.apply_moves(o.SOLVED, "U"), expected)

    def test_six_basic_moves_match_kociemba_cubie_definitions(self):
        for face, cubie_state in KOCIEMBA_MOVES.items():
            with self.subTest(face=face):
                self.assertEqual(o.apply_moves(o.SOLVED, face), kociemba_facelets(*cubie_state))

    def test_superflip_matches_kociemba_documentation(self):
        superflip = "UBULURUFURURFRBRDRFUFLFRFDFDFDLDRDBDLULBLFLDLBUBRBLBDB"
        self.assertEqual(o.apply_moves(o.SOLVED, o.FIXTURE_SEQUENCES[2]), superflip)

    def test_committed_fixture_file_matches_oracle(self):
        committed = FIXTURE_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual(committed, o.fixture_lines(),
                         "spec/fixtures/moves.txt is stale; regenerate it with the oracle")

    def test_fixture_file_covers_all_18_moves(self):
        moves = [line.split("\t")[0] for line in o.fixture_lines() if not line.startswith("#")]
        self.assertEqual(moves[:18], o.ALL_MOVES)
        self.assertEqual(len(o.ALL_MOVES), 18)


class Cubies(unittest.TestCase):
    def test_solved_is_identity(self):
        self.assertEqual(o.cubies(o.SOLVED), (list(range(8)), [0] * 8, list(range(12)), [0] * 12))

    def test_six_basic_moves_match_kociemba_cubie_definitions(self):
        for face, cubie_state in KOCIEMBA_MOVES.items():
            with self.subTest(face=face):
                self.assertEqual(o.cubies(o.apply_moves(o.SOLVED, face)), tuple(map(list, cubie_state)))

    def test_slots_match_kociemba_facelet_indices(self):
        self.assertEqual([o._slot_facelets(n) for n in o.CORNER_NAMES], [list(t) for t in CORNER_FACELET])
        self.assertEqual([o._slot_facelets(n) for n in o.EDGE_NAMES], [list(t) for t in EDGE_FACELET])

    def test_scrambles_read_back_through_kociemba_mapping(self):
        rng = random.Random(3)
        for _ in range(100):
            f = o.apply_moves(o.SOLVED, " ".join(rng.choice(o.ALL_MOVES) for _ in range(30)))
            self.assertEqual(kociemba_facelets(*o.cubies(f)), f)

    def test_superflip_flips_every_edge_in_place(self):
        cp, co, ep, eo = o.cubies(o.apply_moves(o.SOLVED, o.FIXTURE_SEQUENCES[2]))
        self.assertEqual((cp, co, ep, eo), (list(range(8)), [0] * 8, list(range(12)), [1] * 12))

    def test_unknown_and_reflected_pieces_are_none(self):
        f = list(o.SOLVED)
        f[8], f[9] = f[9], f[8]   # URF corner reflected: U and R stickers swapped
        f[5] = "L"                # UR edge now shows L,R: no such piece
        cp, co, ep, eo = o.cubies("".join(f))
        self.assertIsNone(cp[0])
        self.assertIsNone(co[0])
        self.assertIsNone(ep[0])

    def test_twisted_corner_is_read_with_its_twist(self):
        f = list(o.SOLVED)
        f[8], f[9], f[20] = "F", "U", "R"  # URF corner turned so its U sticker is in slot 1
        self.assertEqual(o.cubies("".join(f))[1][0], 1)

    def test_committed_cubie_fixture_file_matches_oracle(self):
        committed = CUBIE_FIXTURE_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual(committed, o.cubie_fixture_lines(),
                         "spec/fixtures/cubies.txt is stale; regenerate it with `make fixtures`")


def is_legal(facelets):
    """Legal by TDD §6 steps 2-4, read through the oracle's own cubie reading."""
    cp, co, ep, eo = o.cubies(facelets)
    if None in cp + ep or sorted(cp) != o._I8 or sorted(ep) != o._I12:
        return False
    return sum(co) % 3 == 0 and sum(eo) % 2 == 0 and o._parity(cp) == o._parity(ep)


class SolverCorpus(unittest.TestCase):
    def test_facelets_from_cubies_inverts_cubies(self):
        rng = random.Random(7)
        for _ in range(200):
            f = o.apply_moves(o.SOLVED, " ".join(rng.choice(o.ALL_MOVES) for _ in range(25)))
            self.assertEqual(o.facelets_from_cubies(*o.cubies(f)), f)
        for _ in range(200):
            c = o.random_legal_cubies(rng)
            self.assertEqual(o.cubies(o.facelets_from_cubies(*c)), tuple(map(list, c)))

    def test_facelets_from_cubies_matches_kociemba_mapping(self):
        rng = random.Random(8)
        for _ in range(100):
            c = o.random_legal_cubies(rng)
            self.assertEqual(o.facelets_from_cubies(*c), kociemba_facelets(*c))

    def test_parity(self):
        self.assertEqual(o._parity(list(range(8))), 0)
        self.assertEqual(o._parity([1, 0, 2, 3]), 1)
        self.assertEqual(o._parity([1, 2, 0, 3]), 0)
        self.assertEqual(o._parity([1, 2, 3, 0]), 1)

    def test_random_states_are_legal_and_spread(self):
        rng = random.Random(9)
        states = [o.random_legal_cubies(rng) for _ in range(3000)]
        for cp, co, ep, eo in states[:300]:
            self.assertTrue(is_legal(o.facelets_from_cubies(cp, co, ep, eo)))
        # Both parities and every corner twist value occur; the URF slot sees every corner.
        self.assertEqual({o._parity(cp) for cp, _, _, _ in states}, {0, 1})
        self.assertEqual({co[0] for _, co, _, _ in states}, {0, 1, 2})
        counts = [sum(1 for cp, _, _, _ in states if cp[0] == piece) for piece in range(8)]
        self.assertTrue(all(250 < n < 500 for n in counts), counts)

    def test_committed_corpus_matches_oracle(self):
        committed = CORPUS_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual(committed, o.corpus_lines(),
                         "spec/fixtures/solver-corpus.txt is stale; regenerate it with `make fixtures`")

    def test_corpus_states_are_legal_and_grouped(self):
        rows = [line.split("\t") for line in o.corpus_lines() if not line.startswith("#")]
        groups = {}
        for group, label, facelets, target in rows:
            groups[group] = groups.get(group, 0) + 1
            self.assertTrue(is_legal(facelets), label)
            if target:
                self.assertTrue(is_legal(target), label)
        self.assertEqual(groups["uniform"], 1000)
        self.assertGreaterEqual(groups["hard"], 10)
        self.assertGreaterEqual(groups["target"], 10)
        self.assertIn("solved", [r[1] for r in rows if r[0] == "near"])
        self.assertEqual(len({r[1] for r in rows}), len(rows), "labels are unique")
        uniform = [r[2] for r in rows if r[0] == "uniform"]
        self.assertEqual(len(set(uniform)), len(uniform))


class ValidationFixtures(unittest.TestCase):
    def test_committed_validation_fixture_file_matches_oracle(self):
        committed = VALIDATION_FIXTURE_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual(committed, o.validation_fixture_lines(),
                         "spec/fixtures/validation.txt is stale; regenerate it with `make fixtures`")

    def test_every_tdd_failure_class_has_a_case(self):
        kinds = {k for _, _, ks in o.validation_cases() for k in ks.split(",") if k}
        self.assertEqual(kinds, {"wrong_length", "unknown_sticker", "wrong_center", "color_count",
                                 "unknown_piece", "duplicate_piece", "edge_flip", "corner_twist",
                                 "parity"})

    def test_edits_keep_nine_of_each_colour_where_intended(self):
        for name, facelets, kinds in o.validation_cases():
            if "color_count" in kinds or "wrong_length" in kinds:
                continue
            with self.subTest(name=name):
                self.assertTrue(all(facelets.count(c) == 9 for c in o.FACES))


class FixCorpus(unittest.TestCase):
    def test_committed_fix_corpus_matches_oracle(self):
        committed = FIX_CORPUS_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual(committed, o.fix_corpus_lines(),
                         "spec/fixtures/fix-corpus.txt is stale; regenerate it with `make fixtures`")

    def test_face_grid_rotation(self):
        # Clockwise as seen from outside: the top row comes from the left column, bottom up.
        f = "abcdUfghi" + o.SOLVED[9:]
        self.assertEqual(o.rotate_face_grid(f, "U", 1)[:9], "gdahUbifc")
        self.assertEqual(o.rotate_face_grid(f, "U", 4), f)
        self.assertEqual(o.rotate_face_grid(o.rotate_face_grid(f, "U", 1), "U", 3), f)
        self.assertEqual(o.rotate_face_grid(o.SOLVED, "R", 2), o.SOLVED)

    def test_rows_are_invalid_and_undone_by_their_edit(self):
        rows = [line.split("\t") for line in o.fix_corpus_lines() if not line.startswith("#")]
        self.assertEqual(len(rows), 3 * o.FIX_CORPUS_PER_KIND)
        for kind, label, invalid, original, edit in rows:
            with self.subTest(label=label):
                self.assertTrue(o.is_legal(original))
                self.assertFalse(o.is_legal(invalid))
                words = edit.split()
                self.assertEqual(words[0], kind)
                f = list(original)
                if kind == "recolor":
                    f[int(words[1])] = words[2]
                    self.assertNotEqual(original[int(words[1])], words[2])
                elif kind == "swap":
                    a, b = int(words[1]), int(words[2])
                    f[a], f[b] = f[b], f[a]
                else:
                    f = list(o.rotate_face_grid(original, words[1], int(words[2])))
                self.assertEqual("".join(f), invalid)
                self.assertTrue(all(invalid[9 * k + 4] == c for k, c in enumerate(o.FACES)))


class Geometry(unittest.TestCase):
    def test_face_frames_are_right_handed(self):
        # Seen from outside, right x up must point out of the face.
        for face, (normal, up, right) in o.FACE_FRAMES.items():
            with self.subTest(face=face):
                self.assertEqual(o._cross(right, up), normal)

    def test_54_distinct_stickers(self):
        self.assertEqual(len(set(o.STICKERS)), 54)

    def test_centres_sit_on_their_axes(self):
        for face_index, face in enumerate(o.FACES):
            self.assertEqual(o.STICKERS[9 * face_index + 4], (o.FACE_FRAMES[face][0],) * 2)

    def test_quarter_turns_are_permutations_moving_20_stickers(self):
        for face, perm in o.QUARTER_TURNS.items():
            with self.subTest(face=face):
                self.assertEqual(sorted(perm), list(range(54)))
                self.assertEqual(sum(1 for i, j in enumerate(perm) if i != j), 20)


class Identities(unittest.TestCase):
    def test_four_quarter_turns_are_identity(self):
        for face in o.FACES:
            self.assertEqual(o.apply_moves(o.SOLVED, " ".join([face] * 4)), o.SOLVED)

    def test_each_move_followed_by_its_inverse_is_identity(self):
        rng = random.Random(1)
        start = o.apply_moves(o.SOLVED, " ".join(rng.choice(o.ALL_MOVES) for _ in range(30)))
        for face in o.FACES:
            for move, inverse in ((face, face + "'"), (face + "2", face + "2")):
                with self.subTest(move=move):
                    self.assertEqual(o.apply_moves(start, move + " " + inverse), start)

    def test_prime_equals_three_quarter_turns_and_double_equals_two(self):
        for face in o.FACES:
            self.assertEqual(o.apply_moves(o.SOLVED, face + "'"), o.apply_moves(o.SOLVED, " ".join([face] * 3)))
            self.assertEqual(o.apply_moves(o.SOLVED, face + "2"), o.apply_moves(o.SOLVED, face + " " + face))

    def test_opposite_faces_commute(self):
        for a, b in (("U", "D"), ("R", "L"), ("F", "B")):
            self.assertEqual(o.apply_moves(o.SOLVED, "{} {}".format(a, b)),
                             o.apply_moves(o.SOLVED, "{} {}".format(b, a)))

    def test_sexy_move_has_order_six(self):
        self.assertEqual(o.apply_moves(o.SOLVED, " ".join(["R U R' U'"] * 6)), o.SOLVED)

    def test_random_sequence_then_reversed_inverse_returns(self):
        rng = random.Random(7)
        for _ in range(50):
            seq = [rng.choice(o.ALL_MOVES) for _ in range(25)]
            inverse = [m[0] + {"": "'", "'": "", "2": "2"}[m[1:]] for m in reversed(seq)]
            self.assertEqual(o.apply_moves(o.SOLVED, " ".join(seq + inverse)), o.SOLVED)

    def test_moves_keep_nine_of_each_colour(self):
        state = o.apply_moves(o.SOLVED, o.FIXTURE_SEQUENCES[1])
        self.assertTrue(all(state.count(face) == 9 for face in o.FACES))


NOTATION_TABLE = ROOT / "spec" / "fixtures" / "notation.txt"


def unescape(text):
    out, i = [], 0
    while i < len(text):
        if text[i] == "\\" and i + 1 < len(text):
            out.append({"n": "\n", "t": "\t", "r": "\r", "\\": "\\"}[text[i + 1]])
            i += 2
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


class NotationTable(unittest.TestCase):
    """The spec's accept/reject table (S1-04) agrees with the oracle's own parser."""

    def test_verdicts(self):
        rows = [l.split("\t") for l in NOTATION_TABLE.read_text(encoding="utf-8").splitlines()
                if l and not l.startswith("#")]
        self.assertGreaterEqual(len(rows), 36)
        for row in rows:
            text = unescape(row[1])
            with self.subTest(row=row[:2]):
                if row[0] == "accept":
                    expected = [(m[0], {"": 1, "2": 2, "'": 3}[m[1:]]) for m in row[2].split()]
                    self.assertEqual(o.parse_moves(text), expected)
                else:
                    self.assertEqual(row[0], "reject")
                    with self.assertRaises(o.OracleError):
                        o.parse_moves(text)


class Notation(unittest.TestCase):
    def test_accepts_grammar_v1(self):
        self.assertEqual(o.parse_moves("  R U2\nF' "), [("R", 1), ("U", 2), ("F", 3)])

    def test_normalises_typographic_primes(self):
        self.assertEqual(o.parse_moves("R′ U’"), [("R", 3), ("U", 3)])

    def test_rejects_unsupported_tokens(self):
        for token in ("r", "Rw", "M", "x", "R3", "R2'", "U'2", "RU"):
            with self.subTest(token=token):
                with self.assertRaises(o.OracleError):
                    o.parse_moves(token)

    def test_caps_input_at_200_tokens(self):
        o.parse_moves(" ".join(["R"] * 200))
        with self.assertRaises(o.OracleError):
            o.parse_moves(" ".join(["R"] * 201))


class Verify(unittest.TestCase):
    def test_verify_solution_and_target(self):
        scrambled = o.apply_moves(o.SOLVED, "R U F")
        self.assertTrue(o.verify(scrambled, "F' U' R'"))
        self.assertFalse(o.verify(scrambled, "F' U' R"))
        target = o.apply_moves(o.SOLVED, "L2")
        self.assertTrue(o.verify(scrambled, "F' U' R' L2", target))

    def test_rejects_malformed_facelets(self):
        for bad in ("U" * 53, "X" * 54, o.SOLVED[:-1] + "x"):
            with self.assertRaises(o.OracleError):
                o.apply_moves(bad, "R")

    def test_cli(self):
        script = str(Path(o.__file__))
        out = subprocess.run([sys.executable, script, "apply", "U"], capture_output=True, text=True)
        self.assertEqual(out.stdout.strip(), o.apply_moves(o.SOLVED, "U"))
        ok = subprocess.run([sys.executable, script, "verify", out.stdout.strip(), "U'"],
                            capture_output=True)
        self.assertEqual(ok.returncode, 0)
        bad = subprocess.run([sys.executable, script, "verify", out.stdout.strip(), "U"],
                             capture_output=True)
        self.assertEqual(bad.returncode, 1)
        err = subprocess.run([sys.executable, script, "apply", "Rw"], capture_output=True)
        self.assertEqual(err.returncode, 2)


if __name__ == "__main__":
    unittest.main()
