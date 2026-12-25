"""Calibrate the scanner's quality-flag thresholds (S3-05, TDD §11) from development
recordings only. Protocol: docs/scan-recordings.md.

Usage: python3 scripts/calibrate_scan.py [--root DIR] [--spec DIR] [--cli PATH] [--jobs N]
                                         [--write] [--header PATH]

Reads only the sessions listed in spec/recordings/development.json from <root>/development/
(each file's SHA-256 checked first), refuses to run if any of them is also a held-out session,
and never opens <root>/heldout. Runs `rubik analyze --json` on every frame (results cached in
<root>/.cache, keyed by the frame's SHA-256, the CLI binary's SHA-256 and its arguments).

Each threshold is chosen from labelled frames: the bursts recorded with its condition are the
positives, the normal bursts the negatives (for measures that need a grid, only frames where a
grid was found). The value maximises balanced accuracy, sits in the middle of the gap between
the two neighbouring measured values, ties go to fewer false flags on normal frames, and it is
rounded to the fewest significant digits that stay near the middle of that gap. Too little
data (under 3 positives or 30 normal frames) keeps the current value.

skewed has two thresholds: skew_aspect is calibrated first; skew_angle_deg then on the angled
frames that aspect does not catch, but never below the largest normal max_angle_error + 1
degree (that bound when every angled frame is caught already).

--write updates spec/scan/frame-thresholds.json and the defaults of struct FrameThresholds in
core/src/frame_analysis.h (a core test checks that both agree).
"""
import argparse
import bisect
import datetime
import hashlib
import json
import math
import os
import re
import sys
from collections import OrderedDict, defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import scan_recordings as sr
from scan_recordings import Failure

HEADER = sr.ROOT / "core" / "src" / "frame_analysis.h"
MIN_POSITIVES = 3
MIN_NORMALS = 30

# threshold, measure, direction ("below": flagged when the measure is under the threshold),
# condition whose bursts are the positives.
THRESHOLDS = (
    ("low_light", "brightness", "below", "dim"),
    ("blur", "sharpness", "below", "motion"),
    ("cell_glare", "max_cell_glare", "above", "glare"),
    ("clipped_margin", "corner_margin", "below", "clipped"),
    ("too_small", "size", "below", "far"),
    ("skew_aspect", "aspect", "below", "angled"),
    ("skew_angle_deg", "max_angle_error", "above", "angled"),
)
# Measures only defined (and flags only set) when a grid was found.
GRID_MEASURES = {"max_cell_glare", "corner_margin", "size", "aspect", "max_angle_error"}


# ---------------------------------------------------------------------------------------------
# Pure logic


def is_flagged(value, threshold, direction):
    return value < threshold if direction == "below" else value > threshold


def round_in_gap(value, low, high):
    """`value` (inside (low, high)) with the fewest significant digits (at least 2) that stays
    within a quarter of the gap's width of it, so no data point changes side."""
    if not (high > low):
        return value
    for digits in range(2, 8):
        r = float("{:.{}g}".format(value, digits))
        if abs(r - value) <= (high - low) / 4 and low < r < high:
            return r
    return value


def choose_threshold(positives, negatives, direction, min_positives=MIN_POSITIVES, min_negatives=MIN_NORMALS):
    """Threshold separating positives (to flag) from negatives (normal frames).

    Returns a dict: status "calibrated" with value, caught, false_positives, balanced_accuracy,
    or status "kept" with a reason.
    """
    out = {"positives": len(positives), "negatives": len(negatives)}
    if len(positives) < min_positives:
        return dict(out, status="kept", reason="{} positive frame(s), need {}".format(len(positives), min_positives))
    if len(negatives) < min_negatives:
        return dict(out, status="kept", reason="{} normal frame(s), need {}".format(len(negatives), min_negatives))
    pos, neg = sorted(positives), sorted(negatives)
    values = sorted(set(pos) | set(neg))
    best = None
    # Gap k lies between values[k-1] and values[k]; "below" flags values[:k], "above" values[k:].
    for k in range(1, len(values)):
        a, b = values[k - 1], values[k]
        if direction == "below":
            tp, fp = bisect.bisect_right(pos, a), bisect.bisect_right(neg, a)
        else:
            tp, fp = len(pos) - bisect.bisect_left(pos, b), len(neg) - bisect.bisect_left(neg, b)
        ba = 0.5 * (tp / len(pos) + (1 - fp / len(neg) if neg else 1))
        key = (round(ba, 12), -fp)
        if best is None or key > best[0]:
            best = (key, a, b, tp, fp, ba)
    if best is None or best[5] <= 0.5:
        return dict(out, status="kept", reason="the measure does not separate the positives from normal frames")
    _, a, b, tp, fp, ba = best
    return dict(out, status="calibrated", value=round_in_gap((a + b) / 2, a, b), caught=tp, false_positives=fp,
                balanced_accuracy=round(ba, 4), gap=[a, b])


def measure_values(records, measure, condition):
    """Values of `measure` on frames of `condition` (grid-found frames only for grid measures)."""
    rows = [r for r in records if r["condition"] == condition]
    if measure in GRID_MEASURES:
        rows = [r for r in rows if r["result"].get("grid_found")]
    return [float(r["result"]["measures"][measure]) for r in rows]


def count_flagged(values, threshold, direction):
    return sum(is_flagged(v, threshold, direction) for v in values)


def calibrate(records, current):
    """Proposed thresholds and evidence per threshold from analysed development frames.

    records: dicts with "condition" and "result" (the CLI's JSON). current: name -> value.
    """
    proposed, evidence = dict(current), OrderedDict()
    for name, measure, direction, condition in THRESHOLDS:
        if name == "skew_angle_deg":
            continue
        pos = measure_values(records, measure, condition)
        neg = measure_values(records, measure, "normal")
        r = choose_threshold(pos, neg, direction)
        if r["status"] == "calibrated":
            proposed[name] = r["value"]
        evidence[name] = _evidence(r, measure, direction, condition, current[name], proposed[name], pos, neg,
                                   records)

    # skewed, stage 2: corner angles on the angled frames the aspect threshold does not catch.
    name, measure, direction, condition = THRESHOLDS[-1]
    angled = [r for r in records if r["condition"] == condition and r["result"].get("grid_found")]
    neg = measure_values(records, measure, "normal")
    pos_all = [float(r["result"]["measures"][measure]) for r in angled]
    if len(angled) < MIN_POSITIVES or len(neg) < MIN_NORMALS:
        r = choose_threshold(pos_all, neg, direction)  # reports why it is kept
    else:
        bound = math.ceil(round((max(neg) + 1.0) * 10, 6)) / 10
        remaining = [float(x["result"]["measures"][measure]) for x in angled
                     if not is_flagged(float(x["result"]["measures"]["aspect"]), proposed["skew_aspect"], "below")]
        if not remaining:
            # No evidence for a tighter angle limit: keep the current one, unless a normal frame
            # would cross it.
            r = {"positives": 0, "negatives": len(neg), "status": "kept", "value": max(current[name], bound),
                 "reason": "every angled frame is caught by skew_aspect, so no evidence for a tighter "
                           "limit (never under the largest normal angle error + 1 degree)"}
        else:
            r = choose_threshold(remaining, neg, direction, min_positives=1, min_negatives=0)
            value = r.get("value", bound)
            if value < bound:
                r["reason"] = "raised to the largest normal angle error + 1 degree"
            r.update(status="calibrated", value=max(value, bound))
        r["bound"] = bound
        proposed[name] = r["value"]
    evidence[name] = _evidence(r, measure, direction, condition, current[name], proposed[name], pos_all, neg,
                               records)
    evidence[name]["stage"] = "angled frames not caught by skew_aspect"
    return proposed, evidence


def _evidence(r, measure, direction, condition, current, value, pos, neg, records):
    rows = [x for x in records if x["condition"] == condition]
    e = OrderedDict([
        ("measure", measure), ("direction", direction), ("condition", condition), ("status", r["status"]),
        ("current", current), ("value", value),
        ("positive_frames", len(rows)), ("positives_measured", len(pos)), ("normals_measured", len(neg)),
        ("positives_caught", count_flagged(pos, value, direction)),
        ("normals_flagged", count_flagged(neg, value, direction)),
    ])
    for key in ("balanced_accuracy", "gap", "bound", "reason"):
        if key in r:
            e[key] = r[key]
    return e


def flags_for(result, t):
    """The core's flag rules (frame_analysis.cpp) applied to a result's measures."""
    m = result["measures"]
    flags = []
    if not result.get("grid_found"):
        flags.append("no_grid")
    if m["brightness"] < t["low_light"]:
        flags.append("low_light")
    if m["sharpness"] < t["blur"]:
        flags.append("blur")
    if result.get("grid_found"):
        if m["max_cell_glare"] > t["cell_glare"]:
            flags.append("glare")
        if m["corner_margin"] < t["clipped_margin"]:
            flags.append("clipped")
        if m["size"] < t["too_small"]:
            flags.append("too_small")
        if m["aspect"] < t["skew_aspect"] or m["max_angle_error"] > t["skew_angle_deg"]:
            flags.append("skewed")
    return flags


def format_float(value):
    """Compact C float literal body: 0.137, 38.5, 40.0."""
    s = repr(float(value))
    if "e" in s or "E" in s:
        s = "{:.10f}".format(value).rstrip("0")
        s = s + "0" if s.endswith(".") else s
    return s


def update_header(text, values):
    """Replaces the numeric defaults of struct FrameThresholds' fields, keeping everything else."""
    start = text.find("struct FrameThresholds {")
    end = text.find("};", start)
    if start < 0 or end < 0:
        raise Failure("struct FrameThresholds not found in the header")
    body = text[start:end]
    for name, value in values.items():
        pattern = re.compile(r"(\bfloat\s+{}\s*=\s*)(-?[0-9]+(?:\.[0-9]*)?(?:[eE][-+]?[0-9]+)?f;)( *)(?=//)?"
                             .format(re.escape(name)))

        def replace(m):
            literal = format_float(value) + "f;"
            # Keep a trailing comment in its column; at least one space before it.
            spaces = max(1, len(m.group(2)) + len(m.group(3)) - len(literal)) if m.group(3) else 0
            return m.group(1) + literal + " " * spaces

        body, n = pattern.subn(replace, body)
        if n != 1:
            raise Failure("FrameThresholds.{} default not found exactly once in the header".format(name))
    return text[:start] + body + text[end:]


def thresholds_record(old, proposed, evidence, sessions, manifest_sha, today):
    record = OrderedDict()
    record["format"] = old.get("format", 1)
    record["source"] = "calibrated by scripts/calibrate_scan.py on {} development sessions ({})".format(sessions, today)
    record["development_manifest_sha256"] = manifest_sha
    record["thresholds"] = OrderedDict((name, proposed[name]) for name, _, _, _ in THRESHOLDS)
    record["evidence"] = evidence
    return record


# ---------------------------------------------------------------------------------------------
# Data


def development_frames(root, spec):
    """Verified development sessions -> list of frame jobs. Never touches <root>/heldout."""
    heldout = sr.load_manifest(spec, "heldout")
    development = sr.load_manifest(spec, "development")
    if development is None:
        raise Failure("no {}: register development sessions first".format(sr.manifest_path(spec, "development")))
    if heldout is None:
        raise Failure("development.json exists without heldout.json; the held-out set must be locked first")
    overlap = {s["id"] for s in heldout["sessions"]} & {s["id"] for s in development["sessions"]}
    if overlap:
        raise Failure("refusing to calibrate: held-out session(s) in development.json: {}".format(
            ", ".join(sorted(overlap))))
    problems, jobs = [], []
    for entry in development["sessions"]:
        folder = Path(root) / "development" / entry["id"]
        diff = sr.compare_files(folder, entry["files"])
        if diff:
            problems.append("{}: {}".format(entry["id"], ", ".join(diff)))
            continue
        session = json.loads((folder / "session.json").read_text(encoding="utf-8"))
        for burst, frame in sr.iter_frames(session):
            jobs.append({"session": entry["id"], "cube": entry["cube"]["label"], "lighting": entry["lighting"],
                         "condition": burst["condition"], "face": burst["face"], "file": frame["file"],
                         "frame": frame, "path": folder / frame["file"], "sha256": entry["files"][frame["file"]]})
    if problems:
        raise Failure("development recordings do not match development.json (run verify):\n  " + "\n  ".join(problems))
    return jobs, development


def analyse(jobs, cli, cache_dir, workers):
    cli_sha = sr.sha256_file(cli)
    cache_dir = Path(cache_dir)
    cache_dir.mkdir(parents=True, exist_ok=True)

    def one(job):
        key = hashlib.sha256("{}\n{}\n{}".format(job["sha256"], cli_sha, json.dumps(sr.cli_args(job["frame"])))
                             .encode()).hexdigest()
        cached = cache_dir / (key + ".json")
        if cached.is_file():
            try:
                return json.loads(cached.read_text())
            except ValueError:
                pass
        result = sr.run_cli(cli, job["frame"], sr.inflate(job["path"].read_bytes()))
        tmp = cached.with_name(cached.name + ".{}.tmp".format(os.getpid()))
        tmp.write_text(json.dumps(result))
        os.replace(tmp, cached)
        return result

    with ThreadPoolExecutor(max_workers=workers) as pool:
        results = list(pool.map(one, jobs))
    return [dict(job, result=result) for job, result in zip(jobs, results)]


# ---------------------------------------------------------------------------------------------
# Report


def report(records, current, proposed, evidence, out=None):
    def p(*a):
        print(*a, file=out or sys.stdout)

    p("{:<15} {:<16} {:<8} {:>9} {:>9}  {:>15}  {:>15}  {}".format(
        "threshold", "measure", "cond.", "current", "proposed", "caught", "normals flagged", "note"))
    for name, measure, direction, condition in THRESHOLDS:
        e = evidence[name]
        note = e["status"] + (": " + e["reason"] if "reason" in e else "")
        if e["positive_frames"] > e["positives_measured"]:
            note += " ({} without a grid not counted)".format(e["positive_frames"] - e["positives_measured"])
        p("{:<15} {:<16} {:<8} {:>9g} {:>9g}  {:>15}  {:>15}  {}".format(
            name, measure + (" <" if direction == "below" else " >"), condition, current[name], proposed[name],
            "{}/{}".format(e["positives_caught"], e["positives_measured"]),
            "{}/{}".format(e["normals_flagged"], e["normals_measured"]), note))
    normal = [r for r in records if r["condition"] == "normal"]
    p("")
    if not normal:
        p("no normal frames")
        return
    grid = [r for r in normal if r["result"].get("grid_found")]
    flagged = [r for r in grid if flags_for(r["result"], proposed)]
    p("normal frames: {}; grid found {} ({:.1%}); flagged by any quality flag with the proposed values: {} "
      "({:.1%} of grid-found)".format(len(normal), len(grid), len(grid) / len(normal), len(flagged),
                                      len(flagged) / len(grid) if grid else 0))
    by_flag = defaultdict(int)
    for r in flagged:
        for f in flags_for(r["result"], proposed):
            by_flag[f] += 1
    if by_flag:
        p("  by flag: " + ", ".join("{} {}".format(k, v) for k, v in sorted(by_flag.items())))
    for key, label in (("session", "session"), ("cube", "cube"), ("lighting", "lighting")):
        groups = defaultdict(list)
        for r in normal:
            groups[r[key]].append(r)
        p("grid found on normal frames per {}:".format(label))
        for k in sorted(groups):
            rows = groups[k]
            found = sum(bool(r["result"].get("grid_found")) for r in rows)
            p("  {:<22} {:>4}/{:<4} {:6.1%}".format(k, found, len(rows), found / len(rows)))


# ---------------------------------------------------------------------------------------------


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=sr.default_root(),
                        help="local recordings folder (default $RUBIK_RECORDINGS or ~/RubikRecordings)")
    parser.add_argument("--spec", type=Path, default=sr.DEFAULT_SPEC, help="the repository's spec folder")
    parser.add_argument("--cli", type=Path, default=sr.DEFAULT_CLI, help="the rubik CLI (default build/core/rubik)")
    parser.add_argument("--header", type=Path, default=HEADER, help="frame_analysis.h to update with --write")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--write", action="store_true",
                        help="update spec/scan/frame-thresholds.json and the defaults in frame_analysis.h")
    args = parser.parse_args(argv)
    try:
        thresholds_path = Path(args.spec) / "scan" / "frame-thresholds.json"
        old = sr.read_json(thresholds_path)
        current = {name: float(old["thresholds"][name]) for name, _, _, _ in THRESHOLDS}
        jobs, _ = development_frames(args.root, args.spec)
        if not jobs:
            raise Failure("development.json lists no frames")
        if not Path(args.cli).is_file():
            raise Failure("{} not found: build it with make core".format(args.cli))
        print("analysing {} frame(s) of {} development session(s) with {}".format(
            len(jobs), len({j["session"] for j in jobs}), args.cli))
        records = analyse(jobs, args.cli, Path(args.root) / ".cache" / "analyze", max(1, args.jobs))
        proposed, evidence = calibrate(records, current)
        report(records, current, proposed, evidence)
        if not args.write:
            print("\n(dry run: --write updates {} and {})".format(thresholds_path, args.header))
            return 0
        manifest_sha = sr.sha256_file(sr.manifest_path(args.spec, "development"))
        today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
        record = thresholds_record(old, proposed, evidence, len({j["session"] for j in jobs}), manifest_sha, today)
        header = Path(args.header)
        new_header = update_header(header.read_text(encoding="utf-8"), record["thresholds"])
        sr.write_json(thresholds_path, record)
        header.write_text(new_header, encoding="utf-8")
        print("\nwrote {} and {}; rebuild and run make core".format(thresholds_path, header))
        return 0
    except Failure as e:
        print("error: {}".format(e), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
