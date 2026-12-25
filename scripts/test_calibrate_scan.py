import json
import re
import shutil
import unittest
from pathlib import Path

import calibrate_scan as cs
import scan_recordings as sr
from test_scan_recordings import Base, fake_cli, make_session, normal_result, quiet

CURRENT = {"low_light": 0.14, "blur": 0.03, "cell_glare": 0.2, "clipped_margin": 0.01, "too_small": 0.4,
           "skew_aspect": 0.6, "skew_angle_deg": 40.0}
# The values committed in spec/scan/frame-thresholds.json (and so in frame_analysis.h).
COMMITTED = json.loads((sr.DEFAULT_SPEC / "scan" / "frame-thresholds.json").read_text())["thresholds"]


def rec(condition, grid=True, **measures):
    r = normal_result(**measures)
    r["grid_found"] = grid
    return {"condition": condition, "result": r, "session": "s", "cube": "A", "lighting": "daylight"}


class ChooseThreshold(unittest.TestCase):
    NEG = [0.30 + 0.01 * k for k in range(30)]

    def test_below_separable_at_gap_midpoint(self):
        r = cs.choose_threshold([0.05, 0.08, 0.11], self.NEG, "below")
        self.assertEqual(r["status"], "calibrated")
        self.assertEqual((r["caught"], r["false_positives"]), (3, 0))
        self.assertEqual(r["gap"], [0.11, 0.30])
        self.assertAlmostEqual(r["value"], 0.2)  # midpoint 0.205, two digits stay in the gap's middle half

    def test_above_separable(self):
        r = cs.choose_threshold([0.6, 0.7, 0.9], [0.01 * k for k in range(30)], "above")
        self.assertEqual((r["caught"], r["false_positives"]), (3, 0))
        self.assertTrue(0.4 < r["value"] < 0.5)

    def test_overlap_maximises_balanced_accuracy(self):
        pos = [0.1, 0.2, 0.35, 0.36]  # two positives sit among the normal frames
        r = cs.choose_threshold(pos, self.NEG, "below")
        # Catching all four would flag 7 normal frames (BA 0.883); catching two flags none (BA 0.75).
        self.assertEqual((r["caught"], r["false_positives"]), (4, 7))
        self.assertTrue(0.36 < r["value"] < 0.37)

    def test_ties_go_to_fewer_false_positives(self):
        # Gap A: catch 1 of 2 positives, 0 false (BA 0.75). Gap B: catch 2 of 2, 15 of 30 normals false
        # (BA 0.75). Same balanced accuracy: the gap with fewer false flags wins.
        neg = [0.5 + 0.01 * k for k in range(30)]
        pos = [0.1, 0.645]
        r = cs.choose_threshold(pos, neg, "below", min_positives=1)
        self.assertEqual((r["caught"], r["false_positives"]), (1, 0))

    def test_too_few_samples_keep_the_value(self):
        self.assertEqual(cs.choose_threshold([0.1, 0.2], self.NEG, "below")["status"], "kept")
        r = cs.choose_threshold([0.1, 0.2, 0.3], self.NEG[:29], "below")
        self.assertEqual(r["status"], "kept")
        self.assertIn("29 normal", r["reason"])

    def test_no_separation_keeps_the_value(self):
        r = cs.choose_threshold([0.9, 0.95, 0.99], self.NEG, "below")
        self.assertEqual(r["status"], "kept")

    def test_rounding_never_crosses_a_data_point(self):
        self.assertEqual(cs.round_in_gap(0.1366, 0.133, 0.140), 0.137)
        self.assertEqual(cs.round_in_gap(38.54, 38.4, 38.7), 38.5)
        self.assertEqual(cs.round_in_gap(0.205, 0.11, 0.30), 0.2)
        for low, high in ((0.12345, 0.12347), (1.0, 1.00002), (40.1, 40.3)):
            v = cs.round_in_gap((low + high) / 2, low, high)
            self.assertTrue(low < v < high, (low, high, v))


class Skew(unittest.TestCase):
    def normals(self):
        return [rec("normal", aspect=0.9, max_angle_error=3.0 + 0.1 * k) for k in range(30)]  # max 5.9

    def test_angle_bound_when_aspect_catches_every_angled_frame(self):
        angled = [rec("angled", aspect=0.3 + 0.01 * k, max_angle_error=30.0) for k in range(5)]
        proposed, evidence = cs.calibrate(self.normals() + angled, CURRENT)
        self.assertTrue(0.34 < proposed["skew_aspect"] < 0.9)
        # No evidence for a tighter angle limit: the current one stays.
        self.assertEqual(proposed["skew_angle_deg"], 40.0)
        self.assertEqual(evidence["skew_angle_deg"]["status"], "kept")
        self.assertEqual(evidence["skew_angle_deg"]["bound"], 6.9)  # largest normal 5.9 + 1
        # ...unless a normal frame would cross it.
        proposed, _ = cs.calibrate(self.normals() + angled, dict(CURRENT, skew_angle_deg=5.0))
        self.assertEqual(proposed["skew_angle_deg"], 6.9)

    def test_angle_from_frames_aspect_misses_but_not_below_the_bound(self):
        angled = [rec("angled", aspect=0.3, max_angle_error=30.0) for _ in range(3)]
        angled += [rec("angled", aspect=0.95, max_angle_error=25.0), rec("angled", aspect=0.95, max_angle_error=6.2)]
        proposed, _ = cs.calibrate(self.normals() + angled, CURRENT)
        self.assertEqual(proposed["skew_angle_deg"], 6.9)  # 6.05 between 5.9 and 6.2 is under the bound
        angled[-1] = rec("angled", aspect=0.95, max_angle_error=20.0)
        proposed, _ = cs.calibrate(self.normals() + angled, CURRENT)
        self.assertTrue(6.9 <= proposed["skew_angle_deg"] < 20.0)
        self.assertAlmostEqual(proposed["skew_angle_deg"], 13.0)

    def test_too_few_angled_frames_keep_both(self):
        angled = [rec("angled", aspect=0.3, max_angle_error=30.0) for _ in range(2)]
        proposed, evidence = cs.calibrate(self.normals() + angled, CURRENT)
        self.assertEqual((proposed["skew_aspect"], proposed["skew_angle_deg"]), (0.6, 40.0))
        self.assertEqual(evidence["skew_angle_deg"]["status"], "kept")

    def test_grid_measures_ignore_frames_without_a_grid(self):
        normals = self.normals() + [rec("normal", grid=False, corner_margin=0.0) for _ in range(10)]
        clipped = [rec("clipped", corner_margin=0.001) for _ in range(3)] + [rec("clipped", grid=False)]
        proposed, evidence = cs.calibrate(normals + clipped, CURRENT)
        e = evidence["clipped_margin"]
        self.assertEqual((e["positive_frames"], e["positives_measured"], e["normals_measured"]), (4, 3, 30))
        self.assertEqual((e["positives_caught"], e["normals_flagged"]), (3, 0))


class Writing(unittest.TestCase):
    def test_header_update_keeps_comments(self):
        text = sr.ROOT.joinpath("core/src/frame_analysis.h").read_text()
        values = dict(COMMITTED, low_light=0.137, skew_angle_deg=38.5)
        new = cs.update_header(text, values)
        self.assertIn("float low_light = 0.137f;      // mean luma", new)
        self.assertIn("float skew_angle_deg = 38.5f;  // a corner angle", new)
        # Comments keep their column; a literal too long for it still gets one space.
        wide = cs.update_header(text, dict(COMMITTED, blur=0.025, clipped_margin=-0.041, cell_glare=0.123456789))
        column = text.index("// mean luma") - text.rindex("\n", 0, text.index("// mean luma"))
        for line in wide.splitlines():
            if "float blur" in line:
                self.assertEqual(line.index("//") + 1, column, line)
        self.assertIn("float clipped_margin = -0.041f; // a grid corner", wide)
        self.assertIn("float cell_glare = 0.123456789f; // a cell", wide)
        self.assertIn("float blur = {}f;".format(cs.format_float(COMMITTED["blur"])), new)
        self.assertEqual(cs.update_header(text, COMMITTED), text)
        self.assertEqual(len(new.splitlines()), len(text.splitlines()))

    def test_format_float(self):
        self.assertEqual(cs.format_float(40), "40.0")
        self.assertEqual(cs.format_float(0.137), "0.137")
        self.assertEqual(cs.format_float(0.00005), "0.00005")

    def test_flags_for_matches_the_core_rules(self):
        self.assertEqual(cs.flags_for(rec("normal")["result"], CURRENT), [])
        r = rec("normal", grid=False, brightness=0.1, max_cell_glare=0.9)["result"]
        self.assertEqual(cs.flags_for(r, CURRENT), ["no_grid", "low_light"])
        r = rec("normal", aspect=0.5, max_angle_error=50, size=0.2, corner_margin=0.0)["result"]
        self.assertEqual(cs.flags_for(r, CURRENT), ["clipped", "too_small", "skewed"])


CONDITION_MEASURES = {
    "dim": {"brightness": 0.06}, "motion": {"sharpness": 0.01}, "glare": {"max_cell_glare": 0.5},
    "clipped": {"corner_margin": 0.002}, "far": {"size": 0.3}, "angled": {"aspect": 0.4, "max_angle_error": 35.0},
}


def measures_for(condition, k):
    if condition == "normal":
        return {"brightness": 0.3 + 0.005 * k, "sharpness": 0.08 + 0.001 * k, "max_cell_glare": 0.01 * (k % 5),
                "corner_margin": 0.05 + 0.001 * k, "size": 0.7 + 0.002 * k, "aspect": 0.85 + 0.001 * k,
                "max_angle_error": 2.0 + 0.1 * k}
    return CONDITION_MEASURES[condition]


class EndToEnd(Base):
    def setUp(self):
        super().setUp()
        self.lock(sids=("20261201-150000-aaaa",))
        self.table = {}
        bursts = [(f, "normal", True) for f in "FRBLUD"] + [("F", c, True) for c in CONDITION_MEASURES]
        make_session(self.root, "development", "20261215-090000-bbbb", bursts=bursts, results=self.table,
                     measures_for=measures_for)
        self.assertEqual(self.run_cmd("register-development"), 0)
        self.cli = fake_cli(self.tmp, self.table)
        (self.spec / "scan").mkdir()
        shutil.copy(sr.DEFAULT_SPEC / "scan" / "frame-thresholds.json", self.spec / "scan")
        self.header = self.tmp / "frame_analysis.h"
        shutil.copy(cs.HEADER, self.header)
        (self.root / "heldout").chmod(0)  # calibration must never open the held-out folder
        self.addCleanup((self.root / "heldout").chmod, 0o755)

    def calibrate(self, *extra):
        return quiet(cs.main, ["--root", str(self.root), "--spec", str(self.spec), "--cli", str(self.cli),
                               "--header", str(self.header), "--jobs", "4"] + list(extra))

    def test_write_updates_json_and_header_consistently(self):
        self.assertEqual(self.calibrate(), 0)
        self.assertEqual(json.loads((self.spec / "scan" / "frame-thresholds.json").read_text())["thresholds"],
                         COMMITTED)  # dry run
        self.assertTrue(any((self.root / ".cache" / "analyze").iterdir()))
        self.assertEqual(self.calibrate("--write"), 0)
        record = json.loads((self.spec / "scan" / "frame-thresholds.json").read_text())
        t = record["thresholds"]
        self.assertTrue(0.06 < t["low_light"] < 0.3)
        self.assertTrue(0.01 < t["blur"] < 0.08)
        self.assertTrue(0.04 < t["cell_glare"] < 0.5)
        self.assertTrue(0.002 < t["clipped_margin"] < 0.05)
        self.assertTrue(0.3 < t["too_small"] < 0.7)
        self.assertTrue(0.4 < t["skew_aspect"] < 0.85)
        # Every angled frame caught by aspect (normals reach 5.5): the committed value stays.
        self.assertEqual(t["skew_angle_deg"], max(COMMITTED["skew_angle_deg"], 6.5))
        self.assertEqual(record["development_manifest_sha256"],
                         sr.sha256_file(sr.manifest_path(self.spec, "development")))
        self.assertIn("on 1 development sessions", record["source"])
        self.assertEqual(record["evidence"]["low_light"]["positives_caught"], 6)
        self.assertEqual(record["evidence"]["low_light"]["normals_flagged"], 0)
        # The core test reads the first "name": occurrence, which must be the threshold.
        text = (self.spec / "scan" / "frame-thresholds.json").read_text()
        header = self.header.read_text()
        for name, value in t.items():
            at = text.find('"{}":'.format(name))
            self.assertEqual(float(re.match(r'\s*([-0-9.e]+)', text[at + len(name) + 3:]).group(1)), value)
            m = re.search(r"float {} = (-?[0-9.]+)f;".format(name), header)
            self.assertEqual(float(m.group(1)), value)

    def test_refuses_development_sessions_in_heldout(self):
        heldout = json.loads(sr.manifest_path(self.spec, "heldout").read_text())
        dev = json.loads(sr.manifest_path(self.spec, "development").read_text())
        dev["sessions"].append(heldout["sessions"][0])
        sr.write_json(sr.manifest_path(self.spec, "development"), dev)
        with self.assertRaisesRegex(sr.Failure, "held-out session"):
            cs.development_frames(self.root, self.spec)
        self.assertEqual(self.calibrate(), 1)

    def test_refuses_changed_development_files(self):
        folder = self.root / "development" / "20261215-090000-bbbb"
        (folder / "F-dim-0.nv12.deflate").write_bytes(sr.deflate(b"other"))
        with self.assertRaisesRegex(sr.Failure, "F-dim-0.nv12.deflate changed"):
            cs.development_frames(self.root, self.spec)

    def test_requires_both_manifests(self):
        sr.manifest_path(self.spec, "heldout").unlink()
        with self.assertRaisesRegex(sr.Failure, "without heldout.json"):
            cs.development_frames(self.root, self.spec)
        sr.manifest_path(self.spec, "development").unlink()
        with self.assertRaisesRegex(sr.Failure, "register development sessions first"):
            cs.development_frames(self.root, self.spec)


if __name__ == "__main__":
    unittest.main()
