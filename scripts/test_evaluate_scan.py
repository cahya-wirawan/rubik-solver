import io
import tempfile
import unittest
from pathlib import Path

import evaluate_scan as ev
import scan_recordings as sr
from test_calibrate_scan import COMMITTED

SOLVED = "".join(face * 9 for face in "URFDLB")


def frame(file, grid=True, **measures):
    result = {"grid_found": grid, "quality": 0, "flags": [], "brightness": 0.5, "sharpness": 0.2,
              "measures": dict({"brightness": 0.5, "sharpness": 0.2, "max_cell_glare": 0.0, "corner_margin": 0.1,
                                "size": 0.7, "aspect": 0.98, "max_angle_error": 2.0}, **measures),
              "cells": [{"lab": [50.0, 0.0, 0.0]} for _ in range(9)] if grid else []}
    return {"file": file, "result": result}


def reading(letters_by_face):
    return {"faces": [{"face": f, "letters": letters_by_face[f],
                       "cells": [{"confidence": 0.9, "lab": [1.0, 2.0, 3.0]} for _ in range(9)]}
                      for f in ev.ORDER]}


class CaptureFrames(unittest.TestCase):
    def test_clean_frames_are_taken_first(self):
        rows = [frame("a"), frame("b", sharpness=0.001), frame("c", grid=False)]
        self.assertEqual([r["file"] for r in ev.capture_frames(rows, COMMITTED)], ["a"])

    def test_flagged_frames_with_a_grid_when_none_is_clean(self):
        rows = [frame("b", sharpness=0.001), frame("c", grid=False)]
        self.assertEqual([r["file"] for r in ev.capture_frames(rows, COMMITTED)], ["b"])

    def test_nothing_without_a_grid(self):
        self.assertEqual(ev.capture_frames([frame("c", grid=False)], COMMITTED), [])


class Scoring(unittest.TestCase):
    def test_wrong_and_unresolved_are_counted_apart(self):
        expected = ev.expected_letters(SOLVED)
        got = dict(expected)
        got["U"] = "UUUURUUU?"
        wrong, unresolved, details = ev.score(reading(got), expected)
        self.assertEqual((wrong, unresolved), (1, 1))
        self.assertEqual(details, [("U", 4, "U", "R"), ("U", 8, "U", "?")])

    def test_expected_letters_follow_the_recorder_layout(self):
        from test_scan_recordings import SCRAMBLED
        self.assertEqual(ev.expected_letters(SOLVED)["F"], "F" * 9)
        self.assertEqual(ev.expected_letters(SCRAMBLED), {f: sr.face_letters(SCRAMBLED, f) for f in ev.ORDER})


class Reporting(unittest.TestCase):
    def results(self, statuses):
        out = []
        for k, status in enumerate(statuses):
            r = {"session": "s{}".format(k), "cube": "A", "kind": "stickered", "lighting": "daylight",
                 "expected": ev.expected_letters(SOLVED), "frames": {f: 6 for f in ev.ORDER}, "status": status}
            if status == "no grid":
                r["missing"] = ["U"]
            else:
                r.update(wrong=0 if status == "exact" else 1, unresolved=0, singles=[(0, 0), None],
                         details=[] if status == "exact" else [("U", 0, "U", "R")],
                         reading=reading(ev.expected_letters(SOLVED)))
            out.append(r)
        return out

    def test_rate_and_target(self):
        out = io.StringIO()
        self.assertAlmostEqual(ev.report(self.results(["exact"] * 19 + ["not exact"]), out), 0.95)
        self.assertIn("exact 19 (95.0%)", out.getvalue())
        self.assertIn("U0 U->R", out.getvalue())
        self.assertIn("20 skipped", out.getvalue())
        out = io.StringIO()
        self.assertAlmostEqual(ev.report(self.results(["exact", "no grid"]), out), 0.5)
        self.assertIn("no frame with a grid on U", out.getvalue())

    def test_fixture_lines(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "classification.txt"
            self.assertEqual(ev.write_fixture(self.results(["exact", "no grid"]), path), 1)
            lines = [l for l in path.read_text().splitlines() if not l.startswith("#")]
            self.assertEqual(len(lines), 1)
            fields = lines[0].split("\t")
            self.assertEqual(fields[:4], ["s0", "A", "stickered", "daylight"])
            self.assertEqual(fields[4].split(), [f * 9 for f in ev.ORDER])
            self.assertEqual(len(fields[5].split()), 54 * 3)


if __name__ == "__main__":
    unittest.main()


class Stability(unittest.TestCase):
    @staticmethod
    def rec(face, condition, index, grid=True, quality=0):
        result = {"grid_found": grid, "quality": quality,
                  "corners": [[0.2, 0.2], [0.8, 0.2], [0.8, 0.8], [0.2, 0.8]] if grid else [],
                  "cells": [{"lab": [50.0, 0.0, 0.0]} for _ in range(9)] if grid else []}
        return {"session": "s", "face": face, "condition": condition,
                "file": "{}-{}-{}.nv12.deflate".format(face, condition, index), "result": result}

    def test_bursts_are_ordered_and_separated(self):
        records = [self.rec("F", "normal", 1), self.rec("F", "normal", 0, grid=False), self.rec("R", "normal", 0)]
        bursts, stdin = ev.burst_lines(records)
        self.assertEqual(list(bursts), [("s", "F", "normal"), ("s", "R", "normal")])
        lines = stdin.split("\n")
        self.assertEqual(lines[0], "-")
        self.assertEqual(len(lines[1].split()), 8 + 27)
        self.assertEqual(lines[2], "")

    def test_runs_count_steady_usable_frames(self):
        frames = [self.rec("F", "normal", i, quality=1 if i == 2 else 0) for i in range(8)]
        bursts, _ = ev.burst_lines(frames)
        # Seven pairs, all steady; frame 2 is flagged, so the longest run is frames 3-7.
        pairs, runs = ev.stability(bursts, "\n".join(["0.0100 0.100 1"] * 7))
        self.assertEqual(len(pairs["normal"]), 7)
        self.assertEqual(runs, [1, 1])
        pairs, runs = ev.stability(bursts, "\n".join(["0.0100 0.100 1"] * 4 + ["0.0900 0.100 0"] + ["0.0100 0.100 1"] * 2))
        self.assertEqual(runs, [0, 1])

    def test_pairs_without_a_grid_are_skipped(self):
        frames = [self.rec("F", "motion", 0), self.rec("F", "motion", 1, grid=False)]
        bursts, _ = ev.burst_lines(frames)
        pairs, runs = ev.stability(bursts, "-")
        self.assertEqual(pairs, {})
        self.assertEqual(runs, [0, 0])
