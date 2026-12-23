import contextlib
import io
import json
import os
import shutil
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import scan_recordings as sr

SOLVED = "".join(c * 9 for c in sr.FACES)
# Ground truth is checked by the oracle (rule 5), so the states come from real scrambles.
SCRAMBLES = {sr.oracle.apply_moves(SOLVED, m): m for m in ("R U", "F R'")}
SCRAMBLED = sr.oracle.apply_moves(SOLVED, "R U")
# The default development state: never a held-out state (docs/scan-recordings.md, rule 6).
DEV_STATE = sr.oracle.apply_moves(SOLVED, "F R'")
W, H = 8, 6  # tiny frames: 48 luma bytes + 2 * 4 * 3 chroma bytes
LOCK = "2026-12-14T10:00:00Z"
_counter = [0]


def frame_bytes(width=W, height=H):
    """Unique NV12 bytes (distinct SHA-256 per call)."""
    _counter[0] += 1
    n = sr.nv12_size(width, height)
    seed = _counter[0].to_bytes(4, "big")
    return (seed * (n // 4 + 1))[:n]


def normal_result(**measures):
    m = {"brightness": 0.5, "sharpness": 0.2, "max_cell_glare": 0.02, "corner_margin": 0.1, "size": 0.8,
         "aspect": 0.95, "max_angle_error": 4.0}
    m.update(measures)
    return {"quality": 0, "flags": [], "grid_found": True, "brightness": m["brightness"],
            "sharpness": m["sharpness"], "glare": 0.0, "measures": m, "corners": [], "cells": [],
            "milliseconds": 1.0}


def make_session(root, set_name, sid, created="2026-12-15T09:00:00Z", facelets=None, bursts=None,
                 frames_per_burst=6, results=None, measures_for=None, scramble=None):
    """Writes <root>/<set>/<sid>/ with raw-DEFLATE NV12 frames.

    bursts: list of (face, condition, verified); default: one verified normal burst per face.
    scramble: default the scramble of a known state, else "" (entered by hand).
    results (dict): filled with sha256(raw NV12) -> fake CLI result, using measures_for(condition, k).
    """
    folder = Path(root) / set_name / sid
    folder.mkdir(parents=True)
    if facelets is None:
        facelets = DEV_STATE if set_name == "development" else SCRAMBLED
    if scramble is None:
        scramble = SCRAMBLES.get(facelets, "")
    if bursts is None:
        bursts = [(f, "normal", True) for f in "FRBLUD"]
    out = []
    k = 0
    for face, condition, verified in bursts:
        frames = []
        for n in range(frames_per_burst):
            name = "{}-{}-{}.nv12.deflate".format(face, condition, n)
            raw = frame_bytes()
            (folder / name).write_bytes(sr.deflate(raw))
            if results is not None:
                measures = measures_for(condition, k) if measures_for else {}
                results[sr.sha256_bytes(raw)] = measures if "grid_found" in measures else normal_result(**measures)
            k += 1
            frames.append({"file": name, "time": 1.0 + n, "width": W, "height": H,
                           "source": {"width": 1920, "height": 1080, "crop": [0, 0, W, H]},
                           "rotation": 90, "mirrored": False, "range": "full", "matrix": "709",
                           "roi": [0, 0, 1, 1], "live": {"quality": 0, "grid_found": True}})
        out.append({"face": face, "condition": condition, "verified": verified,
                    "capture": {"iso": 64.0, "exposure_ms": 16.6, "white_balance": [2.0, 1.0, 1.7],
                                "lens_position": 0.8, "torch": False, "locked": False},
                    "frames": frames})
    session = {"format": 1, "id": sid, "set": set_name, "created": created,
               "device": {"model": "iPhone15,2", "system": "27.2.1", "app": "0.0.0 (1)"},
               "cube": {"label": "A", "kind": "stickered"}, "lighting": "daylight", "note": "",
               "scramble": scramble, "facelets": facelets, "bursts": out}
    (folder / "session.json").write_text(json.dumps(session, indent=1))
    return folder


def edit_session(folder, change):
    path = Path(folder) / "session.json"
    s = json.loads(path.read_text())
    change(s)
    path.write_text(json.dumps(s))


def fake_cli(directory, table):
    """An executable that answers `analyze` with table[sha256(stdin)] (or a normal result)."""
    table_path = Path(directory) / "fake-table.json"
    table_path.write_text(json.dumps(table))
    script = Path(directory) / "fake-rubik"
    script.write_text(
        "#!{}\n"
        "import hashlib, json, sys\n"
        "assert sys.argv[1:3] == ['analyze', '-'] and '--json' in sys.argv, sys.argv\n"
        "table = json.load(open({!r}))\n"
        "key = hashlib.sha256(sys.stdin.buffer.read()).hexdigest()\n"
        "print(json.dumps(table.get(key, {{}})))\n".format(sys.executable, str(table_path)))
    script.chmod(script.stat().st_mode | stat.S_IXUSR)
    return script


def quiet(fn, *args, **kwargs):
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return fn(*args, **kwargs)


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.root = self.tmp / "recordings"
        self.spec = self.tmp / "spec"
        self.root.mkdir()
        self.spec.mkdir()

    def run_cmd(self, *argv):
        return quiet(sr.main, ["--root", str(self.root), "--spec", str(self.spec)] + list(argv))

    def lock(self, sids=("20261212-150000-aaaa",), locked=LOCK):
        for sid in sids:
            make_session(self.root, "heldout", sid, created="2026-12-01T15:00:00Z")
        manifest, _ = sr.build_heldout_manifest(self.root, sr.parse_time(locked))
        sr.write_json(sr.manifest_path(self.spec, "heldout"), manifest)
        return manifest


class Helpers(unittest.TestCase):
    def test_nv12_size(self):
        self.assertEqual(sr.nv12_size(864, 864), 864 * 864 * 3 // 2)
        self.assertEqual(sr.nv12_size(5, 3), 15 + 2 * 3 * 2)

    def test_face_letters(self):
        self.assertEqual(sr.face_letters(SOLVED, "F"), "F" * 9)
        self.assertEqual(sr.face_letters(SCRAMBLED, "U"), "UUUUUUFFF")  # R U from solved

    def test_facelet_errors(self):
        self.assertEqual(sr.facelet_errors(SOLVED), [])
        self.assertTrue(sr.facelet_errors(SOLVED[:53]))
        self.assertTrue(sr.facelet_errors("X" + SOLVED[1:]))
        self.assertTrue(sr.facelet_errors("R" + SOLVED[1:]))  # 10 R, 8 U

    def test_deflate_round_trip_is_raw(self):
        data = frame_bytes()
        packed = sr.deflate(data)
        self.assertEqual(sr.inflate(packed), data)
        import zlib
        self.assertEqual(zlib.decompress(packed, -15), data)

    def test_cli_args(self):
        frame = {"width": 864, "height": 480, "range": "video", "matrix": "601", "rotation": 90,
                 "mirrored": True, "roi": [0, 0, 1, 1]}
        self.assertEqual(sr.cli_args(frame), ["analyze", "-", "--nv12", "864x480", "--range", "video",
                                              "--matrix", "601", "--rotation", "90", "--roi", "0,0,1,1",
                                              "--mirror", "--json"])

    def test_connected_devices_and_bundle_prefix(self):
        listing = {"result": {"devices": [
            {"identifier": "PHONE", "properties": {"hardware": {"reality": "physical"},
                                                   "connection": {"state": "connected"},
                                                   "device": {"name": "My iPhone"}}},
            {"identifier": "OLD", "hardwareProperties": {"reality": "physical"},
             "connectionProperties": {"tunnelState": "disconnected"}},
            {"identifier": "SIM", "properties": {"hardware": {"reality": "simulated"},
                                                 "connection": {"state": "connected"}}},
        ]}}
        self.assertEqual(sr.connected_devices(listing), [("PHONE", "My iPhone")])
        # No active tunnel: a paired phone is reachable on demand; an unpaired one is not.
        idle = {"result": {"devices": [
            {"identifier": "IDLE", "hardwareProperties": {"reality": "physical"},
             "connectionProperties": {"tunnelState": "disconnected", "pairingState": "paired"},
             "deviceProperties": {"name": "Idle iPhone"}},
            {"identifier": "OLD", "hardwareProperties": {"reality": "physical"},
             "connectionProperties": {"tunnelState": "disconnected", "pairingState": "unpaired"}},
        ]}}
        self.assertEqual(sr.connected_devices(idle), [("IDLE", "Idle iPhone")])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "Signing.local.xcconfig"
            self.assertIsNone(sr.bundle_prefix(path))
            path.write_text("// comment\nDEVELOPMENT_TEAM = X\nBUNDLE_ID_PREFIX = com.someone\n")
            self.assertEqual(sr.bundle_prefix(path), "com.someone")


class Validation(Base):
    def validate(self, folder, set_name="heldout"):
        _, errors, warnings = sr.validate_session(folder, set_name)
        return errors, warnings

    def test_complete_session_is_valid(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa")
        self.assertEqual(self.validate(folder), ([], []))

    def test_missing_face(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa",
                              bursts=[(f, "normal", True) for f in "FRBLU"])
        errors, _ = self.validate(folder)
        self.assertTrue(any("face D: 0 normal bursts" in e for e in errors), errors)

    def test_unverified_burst(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa",
                              bursts=[(f, "normal", f != "R") for f in "FRBLUD"])
        errors, _ = self.validate(folder)
        self.assertTrue(any("not verified" in e for e in errors), errors)

    def test_two_bursts_of_one_face(self):
        folder = make_session(self.root, "development", "20261215-090000-aaaa",
                              bursts=[(f, "normal", True) for f in "FRBLUDF"])
        errors, _ = self.validate(folder, "development")
        self.assertTrue(any("face F: 2 normal bursts" in e for e in errors), errors)

    def test_wrong_frame_size(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa")
        (folder / "F-normal-0.nv12.deflate").write_bytes(sr.deflate(b"\0" * 10))
        errors, _ = self.validate(folder)
        self.assertTrue(any("10 bytes decompressed" in e for e in errors), errors)

    def test_missing_and_corrupt_frame(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa")
        (folder / "F-normal-0.nv12.deflate").unlink()
        (folder / "R-normal-0.nv12.deflate").write_bytes(b"not deflate")
        errors, _ = self.validate(folder)
        self.assertTrue(any("file missing" in e for e in errors), errors)
        self.assertTrue(any("does not decompress" in e for e in errors), errors)

    def test_bad_facelets(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa", facelets="U" * 54)
        errors, _ = self.validate(folder)
        self.assertTrue(any("exactly 9 times" in e for e in errors), errors)

    def test_condition_burst_only_in_development(self):
        bursts = [(f, "normal", True) for f in "FRBLUD"] + [("F", "dim", True)]
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa", bursts=bursts)
        errors, _ = self.validate(folder)
        self.assertTrue(any("only normal" in e for e in errors), errors)
        folder = make_session(self.root, "development", "20261215-090000-aaaa", bursts=bursts)
        self.assertEqual(self.validate(folder, "development"), ([], []))

    def test_unknown_condition_set_mismatch_and_bad_metadata(self):
        folder = make_session(self.root, "development", "20261215-090000-aaaa",
                              bursts=[(f, "normal", True) for f in "FRBLUD"] + [("F", "sunny", True)])
        edit_session(folder, lambda s: s.update(set="heldout", lighting="candle", format=2))
        errors, _ = self.validate(folder, "development")
        text = "\n".join(errors)
        for needle in ("sunny", "development folder", "candle", "format is 2"):
            self.assertIn(needle, text)

    def test_frame_count(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa", frames_per_burst=2)
        errors, warnings = self.validate(folder)
        self.assertEqual(errors, [])
        self.assertTrue(any("2 frames" in w for w in warnings))
        edit_session(folder, lambda s: s["bursts"][0].update(frames=[]))
        errors, _ = self.validate(folder)
        self.assertTrue(any("no frames" in e for e in errors), errors)

    def test_incomplete_session(self):
        folder = self.root / "heldout" / "20261212-150000-aaaa"
        folder.mkdir(parents=True)
        s, errors, _ = sr.validate_session(folder, "heldout")
        self.assertIsNone(s)
        self.assertIn("incomplete", errors[0])


class LockAndRegister(Base):
    def test_lock_writes_checksums_and_refuses_a_second_lock(self):
        folder = make_session(self.root, "heldout", "20261212-150000-aaaa", created="2026-12-01T15:00:00Z")
        (folder / ".DS_Store").write_bytes(b"finder")
        self.assertEqual(self.run_cmd("lock-heldout"), 0)
        manifest = json.loads(sr.manifest_path(self.spec, "heldout").read_text())
        self.assertEqual(sr.manifest_errors(manifest, "heldout"), [])
        files = manifest["sessions"][0]["files"]
        self.assertEqual(len(files), 1 + 36)
        self.assertEqual(files["session.json"], sr.sha256_file(folder / "session.json"))
        self.assertNotIn(".DS_Store", files)
        self.assertEqual(manifest["sessions"][0]["facelets"], SCRAMBLED)
        before = sr.manifest_path(self.spec, "heldout").read_bytes()
        self.assertEqual(self.run_cmd("lock-heldout"), 1)
        self.assertEqual(sr.manifest_path(self.spec, "heldout").read_bytes(), before)

    def test_force_new_refused_once_development_exists(self):
        self.lock()
        sr.write_json(sr.manifest_path(self.spec, "development"), {})
        self.assertEqual(self.run_cmd("lock-heldout", "--force-new"), 1)

    def test_lock_refuses_invalid_sessions(self):
        make_session(self.root, "heldout", "20261212-150000-aaaa", bursts=[(f, "normal", True) for f in "FRB"])
        self.assertEqual(self.run_cmd("lock-heldout"), 1)
        self.assertFalse(sr.manifest_path(self.spec, "heldout").exists())

    def test_register_requires_lock(self):
        make_session(self.root, "development", "20261215-090000-aaaa")
        self.assertEqual(self.run_cmd("register-development"), 1)

    def test_register_appends_new_sessions_only(self):
        self.lock()
        make_session(self.root, "development", "20261215-090000-aaaa")
        self.assertEqual(self.run_cmd("register-development"), 0)
        first = json.loads(sr.manifest_path(self.spec, "development").read_text())
        self.assertEqual([s["id"] for s in first["sessions"]], ["20261215-090000-aaaa"])
        self.assertEqual(sr.manifest_errors(first, "development"), [])
        make_session(self.root, "development", "20261216-090000-bbbb", created="2026-12-16T09:00:00Z")
        self.assertEqual(self.run_cmd("register-development"), 0)
        second = json.loads(sr.manifest_path(self.spec, "development").read_text())
        self.assertEqual(second["sessions"][0], first["sessions"][0])
        self.assertEqual(len(second["sessions"]), 2)
        self.assertEqual(self.run_cmd("verify"), 0)

    def test_register_rejects_sessions_created_before_the_lock(self):
        self.lock()
        make_session(self.root, "development", "20261213-090000-aaaa", created="2026-12-13T09:00:00Z")
        self.assertEqual(self.run_cmd("register-development"), 1)
        self.assertFalse(sr.manifest_path(self.spec, "development").exists())

    def test_register_rejects_heldout_cube_states(self):
        self.lock()  # held-out state: SCRAMBLED
        make_session(self.root, "development", "20261215-090000-bbbb", facelets=SCRAMBLED)  # same state
        self.assertEqual(self.run_cmd("register-development"), 1)
        self.assertIsNone(sr.load_manifest(self.spec, "development"))
        shutil.rmtree(self.root / "development" / "20261215-090000-bbbb")
        make_session(self.root, "development", "20261215-090000-cccc")  # DEV_STATE
        self.assertEqual(self.run_cmd("register-development"), 0)
        # The CI check catches a held-out state slipped into development.json by hand.
        dev = sr.load_manifest(self.spec, "development")
        dev["sessions"][0]["facelets"] = SCRAMBLED
        sr.write_json(sr.manifest_path(self.spec, "development"), dev)
        errors = sr.check(self.spec, self.tmp / "missing-rubik", None)[0]
        self.assertTrue(any("held-out cube state" in e for e in errors), errors)

    def test_register_rejects_heldout_ids(self):
        self.lock()
        make_session(self.root, "development", "20261212-150000-aaaa")
        with self.assertRaisesRegex(sr.Failure, "held-out session id"):
            sr.register_development(self.root, sr.load_manifest(self.spec, "heldout"), None, sr.now_utc())

    def test_register_rejects_changed_files(self):
        self.lock()
        folder = make_session(self.root, "development", "20261215-090000-aaaa")
        self.assertEqual(self.run_cmd("register-development"), 0)
        (folder / "F-normal-0.nv12.deflate").write_bytes(sr.deflate(frame_bytes()))
        with self.assertRaisesRegex(sr.Failure, "F-normal-0.nv12.deflate changed"):
            sr.register_development(self.root, sr.load_manifest(self.spec, "heldout"),
                                    sr.load_manifest(self.spec, "development"), sr.now_utc())
        self.assertEqual(self.run_cmd("verify"), 1)


class Import(Base):
    def test_imports_complete_sessions_and_never_overwrites(self):
        device = self.tmp / "device" / "recordings"
        make_session(device, "heldout", "20261212-150000-aaaa")
        (device / "development" / "20261215-090000-bbbb").mkdir(parents=True)  # still being recorded
        self.assertEqual(sr.find_recordings_dir(self.tmp / "device"), device)
        imported, notes, errors = sr.import_sessions(device, self.root)
        self.assertEqual(imported, ["heldout/20261212-150000-aaaa"])
        self.assertEqual(errors, [])
        self.assertTrue(any("incomplete" in n for n in notes))
        self.assertFalse((self.root / "development").exists())
        self.assertEqual(sr.validate_session(self.root / "heldout" / "20261212-150000-aaaa", "heldout")[1], [])
        imported, _, errors = sr.import_sessions(device, self.root)  # identical: nothing to do
        self.assertEqual((imported, errors), ([], []))
        local = self.root / "heldout" / "20261212-150000-aaaa" / "F-normal-0.nv12.deflate"
        local.write_bytes(b"changed")
        imported, _, errors = sr.import_sessions(device, self.root)
        self.assertEqual(imported, [])
        self.assertIn("F-normal-0.nv12.deflate", errors[0])
        self.assertEqual(local.read_bytes(), b"changed")


class Trial(Base):
    def test_trial_sessions_are_pulled_listed_and_analysed_but_never_locked(self):
        device = self.tmp / "device" / "recordings"
        make_session(device, "trial", "20261212-150000-cccc")
        imported, _, errors = sr.import_sessions(device, self.root)
        self.assertEqual((imported, errors), (["trial/20261212-150000-cccc"], []))
        table = {}
        make_session(self.root, "trial", "20261212-160000-dddd", results=table,
                     measures_for=lambda c, k: {"brightness": 0.05} if k == 0 else {})
        for result in table.values():  # the first frame: the replay disagrees with the live analysis
            if result["measures"]["brightness"] < 0.1:
                result["quality"], result["flags"] = 2, ["low_light"]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(sr.main(["--root", str(self.root), "--spec", str(self.spec), "analyze",
                                      "20261212-160000-dddd", "--cli", str(fake_cli(self.tmp, table))]), 0)
        self.assertIn("36 frame(s); desktop replay agrees with the live analysis on 35", out.getvalue())
        self.assertIn("DIFFERENT", out.getvalue())
        # Lock and registration look at their own folders only.
        make_session(self.root, "heldout", "20261212-150000-aaaa", created="2026-12-01T15:00:00Z")
        manifest, _ = sr.build_heldout_manifest(self.root, sr.parse_time(LOCK))
        self.assertEqual([e["id"] for e in manifest["sessions"]], ["20261212-150000-aaaa"])

    def test_analyze_refuses_heldout_sessions(self):
        make_session(self.root, "heldout", "20261212-150000-aaaa", created="2026-12-01T15:00:00Z")
        err = io.StringIO()
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(sr.main(["--root", str(self.root), "--spec", str(self.spec), "analyze",
                                      "20261212-150000-aaaa"]), 1)
        self.assertIn("held-out", err.getvalue())


class GroundTruth(unittest.TestCase):
    def test_scramble_must_give_the_facelets(self):
        self.assertEqual(sr.ground_truth_errors(SCRAMBLED, "R U"), [])
        self.assertIn("scramble leaves", sr.ground_truth_errors(SCRAMBLED, "R U'")[0])
        self.assertIn("scramble", sr.ground_truth_errors(SCRAMBLED, "R x")[0])

    def test_entered_state_must_be_legal_and_scrambled(self):
        self.assertEqual(sr.ground_truth_errors(SCRAMBLED, ""), [])
        twisted = sr.oracle.apply_moves(SOLVED, "R U")
        swapped = twisted[:8] + twisted[9] + twisted[8] + twisted[10:]  # two stickers swapped
        self.assertIn("not a legal", sr.ground_truth_errors(swapped, "")[0])
        self.assertIn("solved", sr.ground_truth_errors(SOLVED, "")[0])
        self.assertIn("string", sr.ground_truth_errors(SCRAMBLED, None)[0])

    def test_sessions_are_checked(self):
        root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, root)
        good = make_session(root, "development", "20261215-090000-aaaa", scramble="")
        self.assertEqual(sr.validate_session(good, "development")[1], [])
        bad = make_session(root, "development", "20261215-090000-bbbb", scramble="U")
        self.assertIn("facelets are not the state the scramble leaves", sr.validate_session(bad, "development")[1])


class Correct(Base):
    SID = "20261212-150000-cccc"

    def session(self, set_name):
        return json.loads((self.root / set_name / self.SID / "session.json").read_text())

    def test_corrects_labels_keeps_the_original_and_pull_accepts_it(self):
        device = self.tmp / "device" / "recordings"
        make_session(device, "heldout", self.SID)
        sr.import_sessions(device, self.root)
        before = self.session("heldout")
        self.assertEqual(self.run_cmd("correct", self.SID, "--cube", "C", "--kind", "stickerless",
                                      "--lighting", "warm-lamp", "--reason", "wrong labels"), 0)
        after = self.session("heldout")
        self.assertEqual((after["cube"], after["lighting"]), ({"label": "C", "kind": "stickerless"}, "warm-lamp"))
        self.assertIn("wrong labels", after["note"])
        self.assertIn("cube A -> C", after["note"])
        for key in ("id", "created", "scramble", "facelets", "bursts"):
            self.assertEqual(after[key], before[key])
        original = sr.original_path(self.root, "heldout", self.SID)
        self.assertEqual(json.loads(original.read_text()), before)
        # The phone still has the original: not a conflict, and the correction stays.
        self.assertEqual(sr.import_sessions(device, self.root), ([], [], []))
        self.assertEqual(self.session("heldout"), after)
        # A change on the phone side still is one.
        edit_session(device / "heldout" / self.SID, lambda s: s.update(note="other"))
        self.assertIn("session.json", sr.import_sessions(device, self.root)[2][0])
        self.assertEqual(self.session("heldout"), after)

    def test_copies_a_trial_session_into_the_heldout_set(self):
        make_session(self.root, "trial", self.SID)
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-heldout", "--reason", "meant for held-out"), 0)
        self.assertEqual(sr.validate_session(self.root / "heldout" / self.SID, "heldout")[1], [])
        self.assertEqual(self.session("trial")["set"], "trial")
        self.assertIn("set trial -> heldout", self.session("heldout")["note"])
        # It is held-out data now, although the trial copy remains.
        self.assertEqual(self.run_cmd("analyze", self.SID), 1)
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-heldout", "--reason", "again"), 1)

    def test_copies_a_trial_session_into_the_development_set_after_the_lock(self):
        self.lock(sids=("20261212-140000-aaaa",))
        make_session(self.root, "trial", self.SID, created="2026-12-15T09:00:00Z", facelets=DEV_STATE)
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-development", "--reason", "meant for development"), 0)
        self.assertEqual(sr.validate_session(self.root / "development" / self.SID, "development")[1], [])
        self.assertIn("set trial -> development", self.session("development")["note"])
        self.assertEqual(self.session("trial")["set"], "trial")
        self.assertEqual(self.run_cmd("register-development"), 0)

    def test_development_needs_the_lock_a_later_session_and_a_new_state(self):
        make_session(self.root, "trial", self.SID, created="2026-12-15T09:00:00Z", facelets=DEV_STATE)
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-development", "--reason", "x"), 1)  # no lock
        self.lock(sids=("20261212-140000-aaaa",))
        early = "20261212-090000-eeee"
        make_session(self.root, "trial", early, created="2026-12-12T09:00:00Z", facelets=DEV_STATE)
        self.assertEqual(self.run_cmd("correct", early, "--to-development", "--reason", "x"), 1)  # before it
        same = "20261215-100000-ffff"
        make_session(self.root, "trial", same, created="2026-12-15T10:00:00Z")  # the held-out state
        self.assertEqual(self.run_cmd("correct", same, "--to-development", "--reason", "x"), 1)
        for sid in (early, same):
            self.assertFalse((self.root / "development" / sid).exists())
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-development", "--to-heldout", "--reason", "x"), 1)

    def test_trial_with_conditions_cannot_become_heldout(self):
        make_session(self.root, "trial", self.SID, bursts=[(f, "normal", True) for f in "FRBLUD"] + [("R", "dim", True)])
        self.assertEqual(self.run_cmd("correct", self.SID, "--to-heldout", "--reason", "x"), 1)
        self.assertFalse((self.root / "heldout" / self.SID).exists())

    def test_locked_sessions_and_sets_do_not_change(self):
        self.lock(sids=(self.SID,))
        before = self.session("heldout")
        self.assertEqual(self.run_cmd("correct", self.SID, "--cube", "Z", "--reason", "x"), 1)
        self.assertEqual(self.session("heldout"), before)
        make_session(self.root, "trial", "20261212-160000-dddd")
        self.assertEqual(self.run_cmd("correct", "20261212-160000-dddd", "--to-heldout", "--reason", "x"), 1)
        self.assertFalse((self.root / "heldout" / "20261212-160000-dddd").exists())


class Check(Base):
    def check(self, cli=None, pinned=None):
        return sr.check(self.spec, cli or (self.tmp / "missing-rubik"), pinned)

    def test_nothing_yet_passes(self):
        errors, notes = self.check()
        self.assertEqual(errors, [])
        self.assertTrue(any("no recording fixtures" in n for n in notes))
        with mock.patch.object(sr, "HELDOUT_MANIFEST_SHA256", None):
            self.assertEqual(self.run_cmd("check", "--cli", str(self.tmp / "missing")), 0)
        # Once pinned, a missing manifest is an error.
        with mock.patch.object(sr, "HELDOUT_MANIFEST_SHA256", "0" * 64):
            self.assertEqual(self.run_cmd("check", "--cli", str(self.tmp / "missing")), 1)

    def test_repository_passes(self):
        errors, _ = sr.check(sr.DEFAULT_SPEC, sr.DEFAULT_CLI, sr.HELDOUT_MANIFEST_SHA256)
        self.assertEqual(errors, [])

    def test_pinned_manifest_must_not_change(self):
        self.lock()
        path = sr.manifest_path(self.spec, "heldout")
        digest = sr.sha256_file(path)
        self.assertEqual(self.check(pinned=digest)[0], [])
        data = json.loads(path.read_text())
        data["sessions"][0]["facelets"] = SOLVED
        sr.write_json(path, data)
        errors, _ = self.check(pinned=digest)
        self.assertTrue(any("heldout.json changed" in e for e in errors), errors)
        path.unlink()
        self.assertTrue(any("missing" in e for e in self.check(pinned=digest)[0]))

    def test_malformed_manifest(self):
        sr.write_json(sr.manifest_path(self.spec, "heldout"), {"format": 1, "set": "heldout", "sessions": []})
        errors, _ = self.check()
        self.assertTrue(any("locked" in e for e in errors), errors)
        self.assertTrue(any("no sessions" in e for e in errors), errors)

    def test_development_before_lock_and_shared_ids(self):
        heldout = self.lock()
        dev_entry = dict(heldout["sessions"][0])
        early = dict(dev_entry, id="20261213-090000-bbbb", created="2026-12-13T09:00:00Z")
        sr.write_json(sr.manifest_path(self.spec, "development"),
                      {"format": 1, "set": "development", "registered": "2026-12-16T00:00:00Z",
                       "sessions": [dict(dev_entry, created="2026-12-15T00:00:00Z"), early]})
        errors, _ = self.check()
        self.assertTrue(any("20261212-150000-aaaa is in both" in e for e in errors), errors)
        self.assertTrue(any("20261213-090000-bbbb was created before" in e for e in errors), errors)


class Fixtures(Base):
    def setUp(self):
        super().setUp()
        self.lock()
        self.table = {}
        make_session(self.root, "development", "20261215-090000-aaaa", results=self.table,
                     bursts=[(f, "normal", True) for f in "FRBLUD"] + [("R", "dim", True)],
                     measures_for=lambda c, k: {"brightness": 0.05} if c == "dim" else {})
        for sha, result in self.table.items():
            if result["measures"]["brightness"] < 0.1:
                result["flags"] = ["low_light"]
        self.assertEqual(self.run_cmd("register-development"), 0)
        self.cli = fake_cli(self.tmp, self.table)

    def test_export_records_ground_truth_and_flags_then_check_passes(self):
        exported = quiet(sr.export_fixtures, self.root, self.spec, self.cli,
                         ["20261215-090000-aaaa/R-dim-0.nv12.deflate", "20261215-090000-aaaa/U-normal-2.nv12.deflate"])
        self.assertEqual(exported, [("20261215-090000-aaaa-R-dim-0.nv12.deflate", ["low_light"]),
                                    ("20261215-090000-aaaa-U-normal-2.nv12.deflate", [])])
        data = json.loads(sr.fixtures_path(self.spec).read_text())
        dim = data["fixtures"][0]
        self.assertEqual((dim["face"], dim["condition"], dim["letters"]), ("R", "dim", "RRRRRRUUU"))  # R face of DEV_STATE
        self.assertEqual(data["fixtures"][1]["letters"], "UUBUUBLLB")  # U face of DEV_STATE
        self.assertEqual(sr.check(self.spec, self.cli, None)[0], [])

        # The CLI now disagrees with the recorded expectation.
        dim["expect"]["flags"] = []
        sr.write_json(sr.fixtures_path(self.spec), data)
        errors = sr.check(self.spec, self.cli, None)[0]
        self.assertTrue(any("expects []" in e for e in errors), errors)

        # A fixture from a held-out session is never allowed.
        dim["session"] = "20261212-150000-aaaa"
        sr.write_json(sr.fixtures_path(self.spec), data)
        errors = sr.check(self.spec, self.cli, None)[0]
        self.assertTrue(any("held-out" in e for e in errors), errors)

    def test_check_detects_changed_and_unlisted_fixture_files(self):
        quiet(sr.export_fixtures, self.root, self.spec, self.cli, ["20261215-090000-aaaa/R-dim-0.nv12.deflate"])
        (sr.fixtures_dir(self.spec) / "20261215-090000-aaaa-R-dim-0.nv12.deflate").write_bytes(sr.deflate(b"x"))
        (sr.fixtures_dir(self.spec) / "stray.nv12.deflate").write_bytes(b"")
        errors = sr.check(self.spec, self.cli, None)[0]
        self.assertTrue(any("SHA-256 differs" in e for e in errors), errors)
        self.assertTrue(any("stray" in e for e in errors), errors)

    def test_export_refuses_heldout_frames(self):
        make_session(self.root, "development", "20261212-150000-aaaa")  # a copy under development/
        with self.assertRaisesRegex(sr.Failure, "held-out frames are never exported"):
            sr.export_fixtures(self.root, self.spec, self.cli, ["20261212-150000-aaaa/F-normal-0.nv12.deflate"])
        self.assertFalse(sr.fixtures_path(self.spec).exists())

    def test_export_refuses_unregistered_and_changed(self):
        with self.assertRaisesRegex(sr.Failure, "not registered"):
            sr.export_fixtures(self.root, self.spec, self.cli, ["20261299-000000-ffff/F-normal-0.nv12.deflate"])
        folder = self.root / "development" / "20261215-090000-aaaa"
        (folder / "F-normal-0.nv12.deflate").write_bytes(sr.deflate(frame_bytes()))
        with self.assertRaisesRegex(sr.Failure, "changed since registration"):
            sr.export_fixtures(self.root, self.spec, self.cli, ["20261215-090000-aaaa/F-normal-0.nv12.deflate"])


def synthetic_face(size=480, cell=120, gap=10):
    """NV12 bytes (BT.709 full range) of a 3x3 grid of coloured squares on dark grey."""
    colours = [(255, 255, 255), (0, 155, 72), (183, 18, 52), (0, 70, 173), (255, 88, 0), (255, 213, 0),
               (0, 155, 72), (255, 255, 255), (183, 18, 52)]
    grid = 3 * cell + 4 * gap
    off = (size - grid) // 2

    def rgb(x, y):
        gx, gy = x - off, y - off
        if 0 <= gx < grid and 0 <= gy < grid:
            cx, cy = (gx - gap) // (cell + gap), (gy - gap) // (cell + gap)
            if 0 <= cx < 3 and 0 <= cy < 3 and (gx - gap) % (cell + gap) < cell and (gy - gap) % (cell + gap) < cell:
                return colours[cy * 3 + cx]
        return (40, 40, 40)

    def yuv(r, g, b):
        y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return y, (b - y) / 1.8556 + 128, (r - y) / 1.5748 + 128

    clamp = lambda v: max(0, min(255, int(round(v))))
    luma = bytearray(clamp(yuv(*rgb(x, y))[0]) for y in range(size) for x in range(size))
    chroma = bytearray()
    for y in range(0, size, 2):
        for x in range(0, size, 2):
            _, u, v = yuv(*rgb(x, y))
            chroma += bytes((clamp(u), clamp(v)))
    return bytes(luma + chroma)


@unittest.skipUnless(sr.DEFAULT_CLI.is_file(), "build/core/rubik not built (make core)")
class RealCli(unittest.TestCase):
    def test_synthetic_face_through_the_cli(self):
        raw = synthetic_face()
        frame = {"width": 480, "height": 480, "range": "full", "matrix": "709", "rotation": 0,
                 "mirrored": False, "roi": [0, 0, 1, 1]}
        result = sr.run_cli(sr.DEFAULT_CLI, frame, raw)
        for key in ("flags", "grid_found", "measures", "cells"):
            self.assertIn(key, result)
        for key in ("brightness", "sharpness", "max_cell_glare", "corner_margin", "size", "aspect",
                    "max_angle_error"):
            self.assertIn(key, result["measures"])
        self.assertTrue(result["grid_found"], result["flags"])


if __name__ == "__main__":
    unittest.main()
