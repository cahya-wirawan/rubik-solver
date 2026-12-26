#!/usr/bin/env python3
"""Colour classification accuracy on the development recordings (S3-03, TDD §10.1).

For each registered development session, every face's normal frames are analysed with the
rubik CLI; the frames a capture would take (no quality flag, or with a grid when none is
clean) are combined and classified by `rubik classify`. A session is exact when all 54
stickers match the ground truth and none is unresolved; the target (TDD §10.1) is at least
95% exact. Single frames (frame k of every face) are scored too, as a harsher first pass.

Never reads held-out recordings (it opens only sessions listed in development.json).
--write-fixture writes spec/fixtures/classification.txt, the combined samples the core test
classifies. Protocol: docs/scan-recordings.md.
"""
import argparse
import json
import os
import subprocess
import sys
from collections import OrderedDict
from pathlib import Path

import calibrate_scan as cs
import scan_recordings as sr

ORDER = "URFDLB"
TARGET = 0.95
FIXTURE = sr.DEFAULT_SPEC / "fixtures" / "classification.txt"


class Failure(Exception):
    pass


def capture_frames(rows, thresholds):
    """The frames a capture would combine: those without a quality flag, else those with a grid."""
    found = [r for r in rows if r["result"].get("grid_found")]
    clean = [r for r in found if not cs.flags_for(r["result"], thresholds)]
    return clean or found


def classify(cli, faces):
    """faces: letter -> list of 9-cell Lab sample lists. Returns `rubik classify --json`."""
    lines = []
    for face in ORDER:
        for cells in faces[face]:
            lines.append(face + " " + " ".join("{:.2f} {:.2f} {:.2f}".format(*lab) for lab in cells))
    proc = subprocess.run([str(cli), "classify", "--json"], input="\n".join(lines) + "\n", stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, universal_newlines=True)
    if proc.returncode != 0:
        raise Failure("{} classify failed: {}".format(cli, proc.stderr.strip()))
    return json.loads(proc.stdout)


def expected_letters(facelets):
    return {face: sr.face_letters(facelets, face) for face in ORDER}


def score(reading, expected):
    """(wrong, unresolved, details) of one classification against the ground truth."""
    wrong, unresolved, details = 0, 0, []
    for f in reading["faces"]:
        for i, (got, want) in enumerate(zip(f["letters"], expected[f["face"]])):
            if got == "?":
                unresolved += 1
                details.append((f["face"], i, want, "?"))
            elif got != want:
                wrong += 1
                details.append((f["face"], i, want, got))
    return wrong, unresolved, details


def evaluate(root, spec, cli, jobs_count):
    jobs, development = cs.development_frames(root, spec)
    jobs = [j for j in jobs if j["condition"] == "normal"]
    records = cs.analyse(jobs, cli, Path(root) / ".cache" / "analyze", jobs_count)
    thresholds = sr.read_json(Path(spec) / "scan" / "frame-thresholds.json")["thresholds"]
    by_session = OrderedDict()
    for r in records:
        by_session.setdefault(r["session"], {}).setdefault(r["face"], []).append(r)
    sessions = {s["id"]: s for s in development["sessions"]}
    results = []
    for sid, faces in by_session.items():
        entry = sessions[sid]
        expected = expected_letters(entry["facelets"])
        chosen = {f: capture_frames(faces.get(f, []), thresholds) for f in ORDER}
        res = {"session": sid, "cube": entry["cube"]["label"], "kind": entry["cube"]["kind"],
               "lighting": entry["lighting"], "expected": expected,
               "frames": {f: len(chosen[f]) for f in ORDER}}
        if any(not chosen[f] for f in ORDER):
            res.update(status="no grid", missing=[f for f in ORDER if not chosen[f]])
            results.append(res)
            continue
        reading = classify(cli, {f: [[c["lab"] for c in r["result"]["cells"]] for r in chosen[f]] for f in ORDER})
        wrong, unresolved, details = score(reading, expected)
        res.update(status="exact" if not wrong and not unresolved else "not exact", wrong=wrong,
                   unresolved=unresolved, details=details, reading=reading)
        # Single frames: frame k of every face, where all six have a grid in frame k.
        singles = []
        for k in range(min(len(faces.get(f, [])) for f in ORDER)):
            frame_k = {f: sorted(faces[f], key=lambda r: r["file"])[k] for f in ORDER}
            if not all(frame_k[f]["result"].get("grid_found") for f in ORDER):
                singles.append(None)
                continue
            one = classify(cli, {f: [[c["lab"] for c in frame_k[f]["result"]["cells"]]] for f in ORDER})
            w, u, _ = score(one, expected)
            singles.append((w, u))
        res["singles"] = singles
        results.append(res)
    return results


def report(results, out=sys.stdout):
    n = len(results)
    exact = sum(r["status"] == "exact" for r in results)
    stickers = sum(54 for r in results if "reading" in r)
    wrong = sum(r.get("wrong", 0) for r in results)
    unresolved = sum(r.get("unresolved", 0) for r in results)
    print("development sessions: {}; exact {} ({:.1%}); target {:.0%}".format(n, exact, exact / n if n else 0, TARGET),
          file=out)
    print("stickers classified: {}; wrong {}; unresolved {}".format(stickers, wrong, unresolved), file=out)
    for r in results:
        line = "  {}  cube {} ({})  {:12}  frames {}  {}".format(
            r["session"], r["cube"], r["kind"], r["lighting"], "/".join(str(r["frames"][f]) for f in ORDER),
            r["status"])
        if r["status"] == "no grid":
            line += ": no frame with a grid on " + ", ".join(r["missing"])
        elif r["status"] != "exact":
            line += ": " + ", ".join("{}{} {}->{}".format(f, i, want, got) for f, i, want, got in r["details"])
        print(line, file=out)
    singles = [s for r in results for s in r.get("singles", []) if s is not None]
    skipped = sum(s is None for r in results for s in r.get("singles", []))
    if singles:
        print("single frames (frame k of every face): {} classified, exact {} ({:.1%}), wrong stickers {}, "
              "unresolved {}; {} skipped (a face without a grid)".format(
                  len(singles), sum(w == 0 and u == 0 for w, u in singles),
                  sum(w == 0 and u == 0 for w, u in singles) / len(singles), sum(w for w, _ in singles),
                  sum(u for _, u in singles), skipped), file=out)
    confidences = sorted((c["confidence"], r["session"], f["face"], i)
                         for r in results if "reading" in r for f in r["reading"]["faces"]
                         for i, c in enumerate(f["cells"]) if i != 4)
    if confidences:
        print("lowest sticker confidences: " + ", ".join(
            "{:.2f} ({} {}{})".format(c, s, f, i) for c, s, f, i in confidences[:5]), file=out)
    return exact / n if n else 0.0


def write_fixture(results, path):
    rows = [r for r in results if "reading" in r]
    with open(path, "w", encoding="utf-8") as out:
        out.write("# Colour classification fixture (S3-03): written by scripts/evaluate_scan.py --write-fixture\n"
                  "# from the development recordings only; never by hand. One line per session:\n"
                  "# <session>\\t<cube>\\t<kind>\\t<lighting>\\t<expected>\\t<samples>\n"
                  "# expected: six groups of nine letters, faces URFDLB, each in image order (the colour of the\n"
                  "# face whose centre the sticker matches); samples: the combined CIELAB sample of each of the\n"
                  "# 54 cells in the same order, as L a b.\n")
        for r in rows:
            expected = " ".join(r["expected"][f] for f in ORDER)
            samples = " ".join("{:.2f} {:.2f} {:.2f}".format(*c["lab"]) for f in r["reading"]["faces"]
                               for c in f["cells"])
            out.write("\t".join([r["session"], r["cube"], r["kind"], r["lighting"], expected, samples]) + "\n")
    return len(rows)


# ---------------------------------------------------------------------------------------------
# Auto-capture stability (S3-08, D-019)

RUN = 5  # steady usable frames auto-capture waits for (ScanModel.framesPerCapture)


def burst_lines(records):
    """Records -> (keys, stdin for `rubik stability`): bursts in frame order, a blank line
    between bursts, '-' for a frame without a grid."""
    bursts = OrderedDict()
    for r in sorted(records, key=lambda r: (r["session"], r["face"], r["condition"], frame_index(r["file"]))):
        bursts.setdefault((r["session"], r["face"], r["condition"]), []).append(r)
    lines = []
    for frames in bursts.values():
        for r in frames:
            res = r["result"]
            if not res.get("grid_found"):
                lines.append("-")
                continue
            numbers = [v for corner in res["corners"] for v in corner] + [v for c in res["cells"] for v in c["lab"]]
            lines.append(" ".join("{:.5f}".format(v) for v in numbers))
        lines.append("")
    return bursts, "\n".join(lines) + "\n"


def frame_index(name):
    return int(name.split("-")[-1].split(".")[0])


def stability(bursts, output):
    """Pairs per condition and, for normal bursts, whether a run of RUN steady usable frames
    occurs. `output` is the CLI's lines, one per consecutive pair in `bursts` order."""
    lines = iter(output.splitlines())
    pairs, runs = {}, [0, 0]
    for (_, _, condition), frames in bursts.items():
        run = best = 0
        for i, r in enumerate(frames):
            usable = r["result"].get("grid_found") and r["result"].get("quality", 1) == 0
            steady = False
            if i > 0:
                fields = next(lines).split()
                if fields != ["-"]:
                    shift, colour, stable = float(fields[0]), float(fields[1]), fields[2] == "1"
                    pairs.setdefault(condition, []).append((shift, colour, stable))
                    steady = stable
            run = run + 1 if usable and steady and run else (1 if usable else 0)
            best = max(best, run)
        if condition == "normal":
            runs[0] += best >= RUN
            runs[1] += 1
    return pairs, runs


def quantile(values, q):
    values = sorted(values)
    return values[min(len(values) - 1, int(q * len(values)))]


def stability_report(pairs, runs, out=sys.stdout):
    print("Frame-to-frame change, development recordings (corner shift: fraction of the grid's side;"
          " colour: CIEDE2000)", file=out)
    print("{:<9} {:>5} {:>16} {:>16} {:>12} {:>8}".format(
        "condition", "pairs", "shift p50/p95", "colour p95/max", "shift max", "steady"), file=out)
    for condition in sorted(pairs):
        v = pairs[condition]
        shifts, colours = [x[0] for x in v], [x[1] for x in v]
        print("{:<9} {:>5} {:>16} {:>16} {:>12.3f} {:>7.1%}".format(
            condition, len(v), "{:.3f}/{:.3f}".format(quantile(shifts, 0.5), quantile(shifts, 0.95)),
            "{:.2f}/{:.2f}".format(quantile(colours, 0.95), max(colours)), max(shifts),
            sum(x[2] for x in v) / len(v)), file=out)
    print("normal bursts with {} steady usable frames in a row: {}/{}".format(RUN, runs[0], runs[1]), file=out)


def evaluate_stability(root, spec, cli, jobs_count):
    jobs, _ = cs.development_frames(root, spec)
    records = cs.analyse(jobs, cli, Path(root) / ".cache" / "analyze", jobs_count)
    bursts, stdin = burst_lines(records)
    proc = subprocess.run([str(cli), "stability"], input=stdin, capture_output=True, text=True)
    if proc.returncode != 0:
        raise Failure("rubik stability failed: " + proc.stderr.strip())
    return stability(bursts, proc.stdout)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", type=Path, default=sr.default_root(),
                        help="local recordings folder (default $RUBIK_RECORDINGS or ~/RubikRecordings)")
    parser.add_argument("--spec", type=Path, default=sr.DEFAULT_SPEC, help="the repository's spec folder")
    parser.add_argument("--cli", type=Path, default=sr.DEFAULT_CLI, help="the rubik CLI (default build/core/rubik)")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--write-fixture", action="store_true", help="write " + str(FIXTURE.relative_to(sr.ROOT)))
    parser.add_argument("--stability", action="store_true",
                        help="report frame-to-frame stability for auto-capture (D-019) instead")
    args = parser.parse_args(argv)
    try:
        if not Path(args.cli).is_file():
            raise Failure("{} not found: build it with make core".format(args.cli))
        if args.stability:
            stability_report(*evaluate_stability(args.root, args.spec, args.cli, max(1, args.jobs)))
            return 0
        results = evaluate(args.root, args.spec, args.cli, max(1, args.jobs))
        if not results:
            raise Failure("development.json lists no sessions")
        rate = report(results)
        if args.write_fixture:
            n = write_fixture(results, Path(args.spec) / "fixtures" / "classification.txt")
            print("wrote {} session(s) to {}".format(n, Path(args.spec) / "fixtures" / "classification.txt"))
        return 0 if rate >= TARGET else 1
    except (Failure, cs.Failure, sr.Failure) as e:
        print("error: {}".format(e), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
