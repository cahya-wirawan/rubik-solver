"""Scan recordings (S3-05): pull them from the iPhone, list them, lock the held-out set,
register development sessions, verify local copies, export fixtures, and check the committed
manifests in CI. Protocol and format: docs/scan-recordings.md.

Usage: python3 scripts/scan_recordings.py [--root DIR] [--spec DIR] COMMAND ...

  pull [--device ID] [--bundle-id ID]   copy new sessions from the connected iPhone
  list                                  sessions and coverage (cube x lighting) per set
  lock-heldout [--force-new]            once: write spec/recordings/heldout.json
  register-development                  add new development sessions to development.json
  verify                                local files match both manifests
  check [--cli PATH]                    CI: manifests, pin, fixtures (no recordings needed)
  export-fixtures --frame ID/FILE ...   copy development frames into spec/fixtures/recordings

--root defaults to $RUBIK_RECORDINGS or ~/RubikRecordings (recordings never go into git);
--spec defaults to the repository's spec/ folder.

Rules (docs/scan-recordings.md): the held-out set is locked before any development session
exists and never edited (its SHA-256 is pinned below once committed); development sessions
are only ever added; nothing here tunes on held-out data.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "oracle"))
import rubik_oracle as oracle  # noqa: E402  (the independent move oracle checks the ground truth)

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SPEC = ROOT / "spec"
DEFAULT_CLI = ROOT / "build" / "core" / "rubik"
SIGNING_XCCONFIG = ROOT / "ios" / "Config" / "Signing.local.xcconfig"

# SHA-256 of spec/recordings/heldout.json. Pin it in the commit after the lock is committed;
# from then on `make recordings-check` fails if the manifest changes.
HELDOUT_MANIFEST_SHA256 = "087b185144c8d58466f087c92fa0de3ff826cf2e613be76a653e51de905b5f82"

FORMAT = 1
SETS = ("heldout", "development")
# Practice sessions for trying the recorder and the scripts: pulled, listed and analysed, never
# locked, registered, calibrated on or exported (docs/scan-recordings.md).
TRIAL = "trial"
PULLED_SETS = SETS + (TRIAL,)
FACES = "URFDLB"
CONDITIONS = ("normal", "dim", "glare", "motion", "far", "angled", "clipped")
KINDS = ("stickered", "stickerless", "tiled", "other")
LIGHTINGS = ("daylight", "warm-lamp", "cool-ceiling")
ROTATIONS = (0, 90, 180, 270)
RANGES = ("full", "video")
MATRICES = ("601", "709")
FRAMES_PER_BURST = 6
ID_RE = re.compile(r"^\d{8}-\d{6}-[0-9a-f]{4}$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")
FRAME_SUFFIX = ".nv12.deflate"


class Failure(Exception):
    """A user-facing error: printed without a traceback, exit status 1."""


# ---------------------------------------------------------------------------------------------
# Pure helpers


def default_root():
    env = os.environ.get("RUBIK_RECORDINGS")
    return Path(env).expanduser() if env else Path.home() / "RubikRecordings"


def nv12_size(width, height):
    """Bytes of a tightly packed NV12 frame: luma, then Cb/Cr pairs at half resolution."""
    return width * height + 2 * ((width + 1) // 2) * ((height + 1) // 2)


def facelet_errors(facelets):
    if not isinstance(facelets, str) or len(facelets) != 54:
        return ["facelets must be a string of 54 letters"]
    errors = []
    if set(facelets) - set(FACES):
        errors.append("facelets may only contain the letters URFDLB")
    elif any(facelets.count(c) != 9 for c in FACES):
        errors.append("facelets must contain each of URFDLB exactly 9 times")
    elif any(facelets[9 * k + 4] != FACES[k] for k in range(6)):
        errors.append("facelets centres must read URFDLB")
    return errors


def ground_truth_errors(facelets, scramble):
    """The ground truth must be the scramble's state, or with no scramble a legal, scrambled
    state entered by hand (docs/scan-recordings.md, rule 5). Checked by the oracle."""
    if not isinstance(scramble, str):
        return ["scramble must be a string (empty: the state was entered by hand)"]
    if scramble.strip():
        try:
            after = oracle.apply_moves(oracle.SOLVED, scramble)
        except oracle.OracleError as e:
            return ["scramble {!r}: {}".format(scramble, e)]
        return [] if after == facelets else ["facelets are not the state the scramble leaves"]
    if not oracle.is_legal(facelets):
        return ["facelets entered by hand are not a legal cube state"]
    if facelets == oracle.SOLVED:
        return ["facelets entered by hand are the solved state"]
    return []


def face_letters(facelets, face):
    """The nine ground-truth letters of `face` (face order URFDLB, nine each, row-major)."""
    k = FACES.index(face)
    return facelets[9 * k:9 * k + 9]


def parse_time(text):
    """ISO 8601 UTC time as written by the recorder and this script ("...Z")."""
    if not isinstance(text, str):
        raise ValueError("not a time: {!r}".format(text))
    t = text[:-1] + "+00:00" if text.endswith("Z") else text
    value = datetime.datetime.fromisoformat(t)
    if value.tzinfo is None:
        raise ValueError("time without a time zone: {}".format(text))
    return value.astimezone(datetime.timezone.utc)


def format_time(value):
    return value.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def now_utc():
    return datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def inflate(data):
    """Raw DEFLATE (RFC 1951), as Apple's NSData.compressed(using: .zlib) writes it."""
    d = zlib.decompressobj(-15)
    out = d.decompress(data) + d.flush()
    if not d.eof:
        raise ValueError("truncated DEFLATE stream")
    return out


def deflate(data):
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(data) + c.flush()


def json_bytes(data):
    return (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode("utf-8")


def write_json(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_bytes(json_bytes(data))
    os.replace(tmp, path)


def read_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise Failure("cannot read {}: {}".format(path, e))


def session_file_hashes(folder):
    """SHA-256 of every file in a session folder (hidden files such as .DS_Store skipped)."""
    hashes = {}
    for p in sorted(Path(folder).iterdir()):
        if p.name.startswith("."):
            continue
        if not p.is_file():
            raise Failure("{}: unexpected entry {} (session folders are flat)".format(folder, p.name))
        hashes[p.name] = sha256_file(p)
    return hashes


def cli_args(frame):
    """`rubik analyze` arguments for one recorded frame (input on standard input)."""
    roi = frame.get("roi", [0, 0, 1, 1])
    args = ["analyze", "-", "--nv12", "{}x{}".format(frame["width"], frame["height"]),
            "--range", frame["range"], "--matrix", str(frame["matrix"]),
            "--rotation", str(frame["rotation"]), "--roi", ",".join(_num(v) for v in roi), "--json"]
    if frame.get("mirrored"):
        args.insert(-1, "--mirror")
    return args


def _num(v):
    return repr(float(v)) if not float(v).is_integer() else str(int(v))


def run_cli(cli, frame, raw):
    """Runs `rubik analyze --json` on decompressed NV12 bytes; returns the parsed result."""
    proc = subprocess.run([str(cli)] + cli_args(frame), input=raw, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE)
    if proc.returncode != 0:
        raise Failure("{} analyze failed ({}): {}".format(cli, proc.returncode,
                                                        proc.stderr.decode(errors="replace").strip()))
    try:
        return json.loads(proc.stdout.decode())
    except ValueError:
        raise Failure("{} analyze printed no JSON: {!r}".format(cli, proc.stdout[:200]))


# ---------------------------------------------------------------------------------------------
# Sessions


def iter_frames(session):
    for burst in session.get("bursts", []):
        for frame in burst.get("frames", []):
            yield burst, frame


def validate_session(folder, expected_set, check_frames=True):
    """Checks a local session folder against format 1 and the set's rules.

    Returns (session or None, errors, warnings). With check_frames, every frame file must exist
    and decompress to the NV12 size of its width and height.
    """
    folder = Path(folder)
    errors, warnings = [], []
    path = folder / "session.json"
    if not path.is_file():
        return None, ["no session.json (incomplete session)"], warnings
    try:
        s = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        return None, ["session.json: {}".format(e)], warnings
    if not isinstance(s, dict):
        return None, ["session.json is not an object"], warnings

    if s.get("format") != FORMAT:
        errors.append("format is {!r}, expected {}".format(s.get("format"), FORMAT))
    if s.get("id") != folder.name:
        errors.append("id {!r} does not match the folder name {}".format(s.get("id"), folder.name))
    if not ID_RE.match(str(s.get("id", ""))):
        errors.append("id {!r} is not YYYYMMDD-HHMMSS-xxxx".format(s.get("id")))
    if s.get("set") != expected_set:
        errors.append("set is {!r} but the session is in the {} folder".format(s.get("set"), expected_set))
    try:
        parse_time(s.get("created"))
    except ValueError:
        errors.append("created {!r} is not an ISO 8601 UTC time".format(s.get("created")))
    cube = s.get("cube")
    if not isinstance(cube, dict) or not str(cube.get("label", "")).strip():
        errors.append("cube.label missing")
    elif cube.get("kind") not in KINDS:
        errors.append("cube.kind {!r} is not one of {}".format(cube.get("kind"), ", ".join(KINDS)))
    if s.get("lighting") not in LIGHTINGS:
        errors.append("lighting {!r} is not one of {}".format(s.get("lighting"), ", ".join(LIGHTINGS)))
    facelet_problems = facelet_errors(s.get("facelets"))
    errors += facelet_problems or ground_truth_errors(s["facelets"], s.get("scramble"))

    bursts = s.get("bursts")
    if not isinstance(bursts, list) or not bursts:
        errors.append("no bursts")
        return s, errors, warnings
    normal = {}
    files = set()
    for n, burst in enumerate(bursts):
        where = "burst {} ({} {})".format(n, burst.get("face"), burst.get("condition"))
        if burst.get("face") not in tuple(FACES):
            errors.append("{}: face must be one of U R F D L B".format(where))
        cond = burst.get("condition")
        if cond not in CONDITIONS:
            errors.append("{}: condition {!r} is not one of {}".format(where, cond, ", ".join(CONDITIONS)))
        elif cond != "normal" and expected_set == "heldout":
            errors.append("{}: held-out sessions contain only normal bursts".format(where))
        if cond == "normal":
            if not burst.get("verified"):
                errors.append("{}: not verified against the cube".format(where))
            normal.setdefault(burst.get("face"), []).append(n)
        frames = burst.get("frames")
        if not isinstance(frames, list) or not frames:
            errors.append("{}: no frames".format(where))
            continue
        if len(frames) < FRAMES_PER_BURST:
            warnings.append("{}: {} frames (the recorder saves {})".format(where, len(frames), FRAMES_PER_BURST))
        for frame in frames:
            errors += ["{}: {}".format(where, e) for e in _frame_errors(folder, frame, files, check_frames)]
    for face in FACES:
        count = len(normal.get(face, []))
        if count != 1:
            errors.append("face {}: {} normal bursts, expected exactly 1".format(face, count))
    listed = files | {"session.json"}
    for p in sorted(folder.iterdir()):
        if not p.name.startswith(".") and p.name not in listed:
            warnings.append("{} is not listed in session.json".format(p.name))
    return s, errors, warnings


def _frame_errors(folder, frame, files, check_frames):
    errors = []
    name = frame.get("file")
    if not isinstance(name, str) or not name.endswith(FRAME_SUFFIX) or "/" in name or name.startswith("."):
        return ["frame file {!r} is not a plain *{} name".format(name, FRAME_SUFFIX)]
    if name in files:
        errors.append("{} listed twice".format(name))
    files.add(name)
    w, h = frame.get("width"), frame.get("height")
    if not (isinstance(w, int) and isinstance(h, int) and 0 < w <= 8192 and 0 < h <= 8192):
        return errors + ["{}: width/height must be integers in 1...8192".format(name)]
    if frame.get("rotation") not in ROTATIONS:
        errors.append("{}: rotation {!r} not in {}".format(name, frame.get("rotation"), ROTATIONS))
    if not isinstance(frame.get("mirrored"), bool):
        errors.append("{}: mirrored must be true or false".format(name))
    if frame.get("range") not in RANGES:
        errors.append("{}: range {!r} not in {}".format(name, frame.get("range"), RANGES))
    if str(frame.get("matrix")) not in MATRICES:
        errors.append("{}: matrix {!r} not in {}".format(name, frame.get("matrix"), MATRICES))
    roi = frame.get("roi")
    if not (isinstance(roi, list) and len(roi) == 4 and all(isinstance(v, (int, float)) for v in roi)):
        errors.append("{}: roi must be 4 numbers".format(name))
    if check_frames:
        path = folder / name
        if not path.is_file():
            errors.append("{}: file missing".format(name))
        else:
            try:
                size = len(inflate(path.read_bytes()))
            except (zlib.error, ValueError) as e:
                errors.append("{}: does not decompress ({})".format(name, e))
            else:
                if size != nv12_size(w, h):
                    errors.append("{}: {} bytes decompressed, a {}x{} NV12 frame has {}".format(
                        name, size, w, h, nv12_size(w, h)))
    return errors


def local_sessions(root, set_name):
    """Session folders of one set under the root, sorted by id."""
    base = Path(root) / set_name
    if not base.is_dir():
        return []
    return sorted(p for p in base.iterdir() if p.is_dir() and not p.name.startswith("."))


def manifest_entry(folder, session):
    return {
        "id": session["id"],
        "created": session["created"],
        "cube": {"label": session["cube"]["label"], "kind": session["cube"]["kind"]},
        "lighting": session["lighting"],
        "facelets": session["facelets"],
        "files": session_file_hashes(folder),
    }


# ---------------------------------------------------------------------------------------------
# Manifests


def manifest_errors(data, set_name):
    """Well-formedness of a manifest (spec/recordings/<set>.json)."""
    if not isinstance(data, dict):
        return ["not a JSON object"]
    errors = []
    if data.get("format") != FORMAT:
        errors.append("format is {!r}, expected {}".format(data.get("format"), FORMAT))
    if data.get("set") != set_name:
        errors.append("set is {!r}, expected {}".format(data.get("set"), set_name))
    stamp = "locked" if set_name == "heldout" else "registered"
    try:
        parse_time(data.get(stamp))
    except ValueError:
        errors.append("{} {!r} is not an ISO 8601 UTC time".format(stamp, data.get(stamp)))
    sessions = data.get("sessions")
    if not isinstance(sessions, list) or not sessions:
        return errors + ["no sessions"]
    seen = set()
    for n, s in enumerate(sessions):
        if not isinstance(s, dict):
            errors.append("session {}: not an object".format(n))
            continue
        sid = s.get("id")
        where = "session {}".format(sid if isinstance(sid, str) else n)
        if not ID_RE.match(str(sid)):
            errors.append("{}: id is not YYYYMMDD-HHMMSS-xxxx".format(where))
        if sid in seen:
            errors.append("{}: listed twice".format(where))
        seen.add(sid)
        try:
            parse_time(s.get("created"))
        except ValueError:
            errors.append("{}: created is not an ISO 8601 UTC time".format(where))
        cube = s.get("cube")
        if not isinstance(cube, dict) or not str(cube.get("label", "")).strip() or cube.get("kind") not in KINDS:
            errors.append("{}: cube needs a label and a kind ({})".format(where, ", ".join(KINDS)))
        if s.get("lighting") not in LIGHTINGS:
            errors.append("{}: lighting {!r} unknown".format(where, s.get("lighting")))
        errors += ["{}: {}".format(where, e) for e in facelet_errors(s.get("facelets"))]
        files = s.get("files")
        if not isinstance(files, dict) or "session.json" not in files:
            errors.append("{}: files must include session.json".format(where))
        else:
            for name, digest in files.items():
                if not isinstance(digest, str) or not SHA_RE.match(digest):
                    errors.append("{}: {} has no SHA-256".format(where, name))
                if "/" in name or name.startswith("."):
                    errors.append("{}: file name {!r} not allowed".format(where, name))
    return errors


def manifest_path(spec, set_name):
    return Path(spec) / "recordings" / "{}.json".format(set_name)


def load_manifest(spec, set_name, required=False):
    path = manifest_path(spec, set_name)
    if not path.exists():
        if required:
            raise Failure("{} does not exist yet".format(path))
        return None
    data = read_json(path)
    errors = manifest_errors(data, set_name)
    if errors:
        raise Failure("{} is malformed:\n  ".format(path) + "\n  ".join(errors))
    return data


def compare_files(folder, expected):
    """Differences between a local session folder and a manifest's file hashes."""
    folder = Path(folder)
    if not folder.is_dir():
        return ["missing"]
    problems = []
    actual = session_file_hashes(folder)
    for name, digest in sorted(expected.items()):
        if name not in actual:
            problems.append("{} missing".format(name))
        elif actual[name] != digest:
            problems.append("{} changed".format(name))
    for name in sorted(set(actual) - set(expected)):
        problems.append("{} not in the manifest".format(name))
    return problems


def build_heldout_manifest(root, locked):
    """Validates every local held-out session and returns (manifest, warnings)."""
    folders = local_sessions(root, "heldout")
    if not folders:
        raise Failure("no held-out sessions in {}".format(Path(root) / "heldout"))
    problems, warnings, entries = [], [], []
    for folder in folders:
        s, errors, warns = validate_session(folder, "heldout")
        problems += ["{}: {}".format(folder.name, e) for e in errors]
        warnings += ["{}: {}".format(folder.name, w) for w in warns]
        if not errors:
            if parse_time(s["created"]) > locked:
                problems.append("{}: created after the lock time".format(folder.name))
            entries.append(manifest_entry(folder, s))
    if problems:
        raise Failure("held-out sessions are not ready to lock (fix or remove them):\n  " + "\n  ".join(problems))
    warnings += coverage_warnings(entries, "held-out")
    return {"format": FORMAT, "set": "heldout", "locked": format_time(locked), "sessions": entries}, warnings


def coverage_warnings(entries, label):
    cubes = sorted({e["cube"]["label"] for e in entries})
    missing = ["{} x {}".format(c, l) for c in cubes for l in LIGHTINGS
               if not any(e["cube"]["label"] == c and e["lighting"] == l for e in entries)]
    warnings = []
    if len(cubes) < 4:
        warnings.append("{} set has {} cube(s); the protocol asks for at least 4".format(label, len(cubes)))
    if missing:
        warnings.append("{} set lacks cube x lighting: {}".format(label, ", ".join(missing)))
    return warnings


def register_development(root, heldout, development, now):
    """Returns (new development manifest, added ids, warnings); raises Failure on any problem.

    Existing entries are never modified; a registered session whose local files changed is an
    error. All-or-nothing: if any local session is rejected, nothing is registered.
    """
    locked = parse_time(heldout["locked"])
    heldout_ids = {s["id"] for s in heldout["sessions"]}
    heldout_states = {s["facelets"] for s in heldout["sessions"]}
    registered = {s["id"]: s for s in (development or {}).get("sessions", [])}
    problems, warnings, added = [], [], []
    for folder in local_sessions(root, "development"):
        sid = folder.name
        if sid in heldout_ids:
            problems.append("{}: is a held-out session id".format(sid))
            continue
        if sid in registered:
            diff = compare_files(folder, registered[sid]["files"])
            if diff:
                problems.append("{}: registered, but local files differ: {}".format(sid, ", ".join(diff)))
            continue
        s, errors, warns = validate_session(folder, "development")
        warnings += ["{}: {}".format(sid, w) for w in warns]
        if errors:
            problems += ["{}: {}".format(sid, e) for e in errors]
            continue
        if parse_time(s["created"]) <= locked:
            problems.append("{}: created {} is not after the held-out lock {}".format(
                sid, s["created"], heldout["locked"]))
            continue
        if s["facelets"] in heldout_states:
            problems.append("{}: its cube state is a held-out state; scramble anew (rule 6)".format(sid))
            continue
        added.append(manifest_entry(folder, s))
    if problems:
        raise Failure("development sessions rejected (nothing registered; fix or remove them):\n  "
                      + "\n  ".join(problems))
    if not added:
        return development, [], warnings
    sessions = list((development or {}).get("sessions", [])) + sorted(added, key=lambda e: e["id"])
    manifest = {"format": FORMAT, "set": "development", "registered": format_time(now), "sessions": sessions}
    return manifest, [e["id"] for e in added], warnings


# ---------------------------------------------------------------------------------------------
# Import from the device (pull)


def find_recordings_dir(copied):
    """The folder holding heldout/ and development/ inside what devicectl copied."""
    copied = Path(copied)
    for candidate in (copied / "recordings", copied):
        if any((candidate / s).is_dir() for s in PULLED_SETS):
            return candidate
    return None


def import_sessions(source, root):
    """Copies complete sessions (with session.json) from `source`/<set>/<id>/ into the root.

    Identical files are skipped; a local file that differs is an error (that session is not
    touched), except a session.json whose labels were corrected here (`correct`): it stays as
    corrected while the phone still has the original. session.json is copied last, so an interrupted import never looks complete.
    Returns (imported ids, skipped notes, errors).
    """
    imported, notes, errors = [], [], []
    for set_name in PULLED_SETS:
        base = Path(source) / set_name
        if not base.is_dir():
            continue
        for src in sorted(p for p in base.iterdir() if p.is_dir() and not p.name.startswith(".")):
            if not (src / "session.json").is_file():
                notes.append("{}/{}: incomplete (no session.json), not imported".format(set_name, src.name))
                continue
            dest = Path(root) / set_name / src.name
            files = sorted((p for p in src.iterdir() if p.is_file() and not p.name.startswith(".")),
                           key=lambda p: p.name == "session.json")
            conflicts = [p.name for p in files
                         if (dest / p.name).exists() and sha256_file(dest / p.name) != sha256_file(p)]
            original = original_path(root, set_name, src.name)
            if conflicts == ["session.json"] and original.is_file() \
                    and sha256_file(original) == sha256_file(src / "session.json"):
                conflicts = []
            if conflicts:
                errors.append("{}/{}: local files differ, not overwritten: {}".format(
                    set_name, src.name, ", ".join(conflicts)))
                continue
            copied = 0
            dest.mkdir(parents=True, exist_ok=True)
            for p in files:
                if (dest / p.name).exists():
                    continue
                tmp = dest / (".{}.part".format(p.name))
                shutil.copyfile(p, tmp)
                os.replace(tmp, dest / p.name)
                copied += 1
            if copied:
                imported.append("{}/{}".format(set_name, src.name))
    return imported, notes, errors


def original_path(root, set_name, sid):
    """Where `correct` keeps a session's session.json as recorded."""
    return Path(root) / ".originals" / set_name / (sid + ".session.json")


def correct_session(root, spec, sid, reason, label=None, kind=None, lighting=None, to_heldout=False,
                    to_development=False):
    """Corrects the labels of a session not yet in a manifest; returns (set, changes).

    Only cube label, cube kind and lighting can change. With to_heldout a trial session is
    copied into the held-out set (before the lock); with to_development, into the development
    set (after the lock, with a state that is not a held-out state, rule 6). Pictures, scramble and ground truth are never touched. The
    note records every change, and the session.json as recorded is kept in <root>/.originals.
    """
    if not reason.strip():
        raise Failure("give a reason for the correction")
    for set_name in SETS:
        manifest = load_manifest(spec, set_name)
        if manifest and any(e["id"] == sid for e in manifest["sessions"]):
            raise Failure("{} is in the {} manifest and can no longer change".format(sid, set_name))
    found = [n for n in PULLED_SETS if (Path(root) / n / sid / "session.json").is_file()]
    if to_heldout and to_development:
        raise Failure("a session moves to one set only")
    if to_development:
        if found != [TRIAL]:
            raise Failure("{} is not a trial-only session (found in: {})".format(sid, ", ".join(found) or "no set"))
        heldout = load_manifest(spec, "heldout")
        if heldout is None:
            raise Failure("the held-out set is not locked yet: development sessions come after the lock")
        trial = validate_session(Path(root) / TRIAL / sid, TRIAL)[0] or {}
        try:
            after_lock = parse_time(trial.get("created")) > parse_time(heldout["locked"])
        except ValueError:
            after_lock = False
        if not after_lock:
            raise Failure("{} was not created after the held-out lock {} (rule 3)".format(sid, heldout["locked"]))
        if trial.get("facelets") in {e["facelets"] for e in heldout["sessions"]}:
            raise Failure("{}: its cube state is a held-out state (rule 6)".format(sid))
        source, target = TRIAL, "development"
    elif to_heldout:
        if found != [TRIAL]:
            raise Failure("{} is not a trial-only session (found in: {})".format(sid, ", ".join(found) or "no set"))
        if load_manifest(spec, "heldout") is not None:
            raise Failure("the held-out set is locked")
        source, target = TRIAL, "heldout"
    else:
        if not found:
            raise Failure("no session {} in {}".format(sid, root))
        source = target = "heldout" if "heldout" in found else found[0]
    folder = Path(root) / source / sid
    session, errors, _ = validate_session(folder, source)
    if errors:
        raise Failure("{}: {}".format(sid, "; ".join(errors)))
    changes = []

    def change(name, holder, key, value):
        if value is not None and holder[key] != value:
            changes.append("{} {} -> {}".format(name, holder[key], value))
            holder[key] = value

    change("cube", session["cube"], "label", label)
    change("kind", session["cube"], "kind", kind)
    change("lighting", session, "lighting", lighting)
    change("set", session, "set", target)
    if not changes:
        return target, changes
    session["note"] = "; ".join(filter(None, [
        session.get("note", ""), "corrected ({}): {}".format(reason.strip(), ", ".join(changes))]))
    data = json_bytes(session)
    original = original_path(root, target, sid)
    if not original.exists():
        original.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(folder / "session.json", original)
    with tempfile.TemporaryDirectory(dir=str(root), prefix=".correct-") as tmp:
        staged = Path(tmp) / sid  # validated before anything in the set changes
        shutil.copytree(folder, staged)
        (staged / "session.json").write_bytes(data)
        errors = validate_session(staged, target)[1]
        if errors:
            raise Failure("{}: the correction is not valid: {}".format(sid, "; ".join(errors)))
        dest = Path(root) / target / sid
        if source == target:
            os.replace(staged / "session.json", dest / "session.json")
        else:
            dest.parent.mkdir(parents=True, exist_ok=True)
            os.replace(staged, dest)
    return target, changes


def cmd_correct(args):
    target, changes = correct_session(args.root, args.spec, args.session, args.reason, args.cube, args.kind,
                                      args.lighting, args.to_heldout, args.to_development)
    print("{}/{}: {}".format(target, args.session, ", ".join(changes) or "nothing to change"))
    return 0


def connected_devices(devices_json):
    """Physical devices `devicectl` can reach, from `devicectl list devices --json-output`.

    Devices with an active tunnel come first; if there are none, paired devices whose tunnel is
    idle (devicectl brings it up on demand, e.g. an iPhone paired over the local network).
    """
    connected, paired = [], []
    for d in devices_json.get("result", {}).get("devices", []):
        props = d.get("properties", {})
        hw = props.get("hardware") or d.get("hardwareProperties", {})
        conn = props.get("connection") or {}
        legacy = d.get("connectionProperties", {})
        state = conn.get("state") or legacy.get("tunnelState")
        pairing = conn.get("pairingState") or legacy.get("pairingState")
        if hw.get("reality") != "physical":
            continue
        name = (props.get("device") or {}).get("name") or d.get("deviceProperties", {}).get("name", "")
        entry = (d.get("identifier") or hw.get("udid"), name)
        if state == "connected":
            connected.append(entry)
        elif pairing == "paired":
            paired.append(entry)
    return connected or paired


def bundle_prefix(xcconfig):
    try:
        text = Path(xcconfig).read_text(encoding="utf-8")
    except OSError:
        return None
    m = re.search(r"^\s*BUNDLE_ID_PREFIX\s*=\s*(\S+)", text, re.M)
    return m.group(1) if m else None


def cmd_pull(args):
    bundle = args.bundle_id
    if not bundle:
        prefix = bundle_prefix(SIGNING_XCCONFIG)
        if not prefix:
            raise Failure("no BUNDLE_ID_PREFIX in {}; pass --bundle-id".format(SIGNING_XCCONFIG))
        bundle = prefix + ".RubikSolver"
    with tempfile.TemporaryDirectory() as tmp:
        device = args.device
        if not device:
            out = Path(tmp) / "devices.json"
            subprocess.run(["xcrun", "devicectl", "list", "devices", "--json-output", str(out)],
                           stdout=subprocess.DEVNULL, check=True)
            devices = connected_devices(json.loads(out.read_text()))
            if len(devices) != 1:
                listing = "".join("\n  {} {}".format(i, n) for i, n in devices)
                raise Failure("{} connected devices; pass --device{}".format(len(devices) or "no", listing))
            device = devices[0][0]
            print("device {} {}".format(device, devices[0][1]))
        dest = Path(tmp) / "copy"
        dest.mkdir()
        subprocess.run(["xcrun", "devicectl", "device", "copy", "from", "--device", device,
                        "--domain-type", "appDataContainer", "--domain-identifier", bundle,
                        "--source", "Documents/recordings", "--destination", str(dest)], check=True)
        source = find_recordings_dir(dest)
        if source is None:
            print("no recordings on the device")
            return 0
        imported, notes, errors = import_sessions(source, args.root)
    for line in notes:
        print(line)
    for line in imported:
        print("imported {}".format(line))
    print("{} session(s) imported into {}".format(len(imported), args.root))
    if errors:
        raise Failure("\n".join(errors))
    return 0


# ---------------------------------------------------------------------------------------------
# list, lock, register, verify


def cmd_list(args):
    root = Path(args.root)
    print("recordings in {}".format(root))
    for set_name in PULLED_SETS:
        folders = local_sessions(root, set_name)
        print("\n{} ({} session(s))".format(set_name, len(folders)))
        complete = []
        for folder in folders:
            s, errors, _ = validate_session(folder, set_name, check_frames=False)
            if s is None:
                print("  {}  {}".format(folder.name, errors[0]))
                continue
            bursts = s.get("bursts") or []
            normal = sum(b.get("condition") == "normal" for b in bursts)
            conds = sorted({b.get("condition") for b in bursts if b.get("condition") != "normal"})
            cube = s.get("cube") or {}
            print("  {}  cube {} ({})  {}  {}  normal {}/6{}  {}".format(
                folder.name, cube.get("label"), cube.get("kind"), s.get("lighting"), s.get("created"), normal,
                "  conditions " + ",".join(conds) if conds else "",
                "complete" if not errors else "INCOMPLETE: " + "; ".join(errors[:2])))
            if not errors:
                complete.append(s)
        if complete:
            print_coverage(complete)
    if not any(local_sessions(root, s) for s in PULLED_SETS):
        print("\nnothing recorded yet: record sessions with Settings > Developer > Scan recorder, then run pull")
    return 0


def cmd_analyze(args):
    """Replays one trial or development session through the CLI, frame by frame, next to what
    the phone's live analysis reported. Held-out sessions are refused (rule 2)."""
    root = Path(args.root)
    # First, since a trial session copied into the held-out set still exists as a trial.
    if any(folder.name == args.session for folder in local_sessions(root, "heldout")):
        raise Failure("{} is a held-out session: it is never analysed for tuning".format(args.session))
    matches = [(set_name, folder) for set_name in (TRIAL, "development")
               for folder in local_sessions(root, set_name) if folder.name == args.session]
    if not matches:
        raise Failure("no trial or development session {} in {}".format(args.session, root))
    set_name, folder = matches[0]
    session, errors, warnings = validate_session(folder, set_name)
    if session is None:
        raise Failure("; ".join(errors))
    for problem in errors + warnings:
        print("note: " + problem)
    letters = session.get("facelets", "")
    agree = total = 0
    for burst, frame in iter_frames(session):
        raw = zlib.decompress((folder / frame["file"]).read_bytes(), -15)
        result = run_cli(args.cli, frame, raw)
        live = frame.get("live") or {}
        same = live.get("quality") == result["quality"]
        agree += same
        total += 1
        face = burst.get("face")
        truth = ""
        if face in FACES and len(letters) == 54:
            k = FACES.index(face) * 9
            truth = letters[k:k + 9]
        print("{:<28} {} {:<8} {:<28} live {:<3} {}  truth {}".format(
            frame["file"], face, burst.get("condition"), ",".join(result["flags"]) or "ok",
            live.get("quality"), "same" if same else "DIFFERENT", truth))
    print("{} frame(s); desktop replay agrees with the live analysis on {}".format(total, agree))
    return 0


def print_coverage(sessions):
    cubes = sorted({s["cube"]["label"] for s in sessions})
    width = max(len(l) for l in LIGHTINGS)
    print("  coverage (complete sessions):")
    print("    {:<6}".format("cube") + "".join(" {:>{}}".format(l, width) for l in LIGHTINGS))
    for c in cubes:
        counts = [sum(s["cube"]["label"] == c and s["lighting"] == l for s in sessions) for l in LIGHTINGS]
        print("    {:<6}".format(c) + "".join(" {:>{}}".format(n, width) for n in counts))


def cmd_lock_heldout(args):
    path = manifest_path(args.spec, "heldout")
    if path.exists():
        if not args.force_new:
            raise Failure("{} exists: the held-out set is locked once and never edited".format(path))
        if HELDOUT_MANIFEST_SHA256 is not None:
            raise Failure("the held-out manifest is pinned; it cannot be replaced")
        if manifest_path(args.spec, "development").exists():
            raise Failure("development sessions are registered against this lock; it cannot be replaced")
        print("--force-new: replacing the unpinned {}".format(path))
    manifest, warnings = build_heldout_manifest(args.root, now_utc())
    for w in warnings:
        print("warning: " + w)
    write_json(path, manifest)
    digest = sha256_file(path)
    print("locked {} held-out session(s) into {}".format(len(manifest["sessions"]), path))
    print("sha256 {}".format(digest))
    print("Commit it, then pin it: set HELDOUT_MANIFEST_SHA256 = \"{}\" in scripts/scan_recordings.py".format(digest))
    return 0


def cmd_register_development(args):
    heldout = load_manifest(args.spec, "heldout")
    if heldout is None:
        raise Failure("lock the held-out set first (lock-heldout): development sessions come after the lock")
    development = load_manifest(args.spec, "development")
    manifest, added, warnings = register_development(args.root, heldout, development, now_utc())
    for w in warnings:
        print("warning: " + w)
    if not added:
        print("no new development sessions")
        return 0
    write_json(manifest_path(args.spec, "development"), manifest)
    for sid in added:
        print("registered {}".format(sid))
    for w in coverage_warnings(manifest["sessions"], "development"):
        print("note: " + w)
    return 0


def cmd_verify(args):
    bad = 0
    known = set()
    for set_name in SETS:
        manifest = load_manifest(args.spec, set_name)
        if manifest is None:
            print("{}: no manifest".format(set_name))
            continue
        ok = 0
        for entry in manifest["sessions"]:
            known.add((set_name, entry["id"]))
            problems = compare_files(Path(args.root) / set_name / entry["id"], entry["files"])
            if problems:
                bad += 1
                print("{}/{}: {}".format(set_name, entry["id"], ", ".join(problems)))
            else:
                ok += 1
        print("{}: {} of {} session(s) match".format(set_name, ok, len(manifest["sessions"])))
    for set_name in SETS:
        for folder in local_sessions(args.root, set_name):
            if (set_name, folder.name) not in known:
                print("{}/{}: not in a manifest".format(set_name, folder.name))
    if bad:
        raise Failure("{} session(s) missing or changed".format(bad))
    return 0


# ---------------------------------------------------------------------------------------------
# Fixtures and the CI check


def fixtures_path(spec):
    return Path(spec) / "fixtures" / "recordings.json"


def fixtures_dir(spec):
    return Path(spec) / "fixtures" / "recordings"


def check(spec, cli, pinned):
    """Everything `make recordings-check` checks; returns (errors, notes)."""
    errors, notes = [], []
    manifests = {}
    for set_name in SETS:
        path = manifest_path(spec, set_name)
        if not path.exists():
            notes.append("{}: none yet".format(path.name))
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as e:
            errors.append("{}: not JSON ({})".format(path.name, e))
            continue
        problems = manifest_errors(data, set_name)
        errors += ["{}: {}".format(path.name, p) for p in problems]
        if not problems:
            manifests[set_name] = data
            notes.append("{}: {} session(s)".format(path.name, len(data["sessions"])))
    heldout_path = manifest_path(spec, "heldout")
    if pinned is not None:
        if not heldout_path.exists():
            errors.append("heldout.json is pinned but missing")
        elif sha256_file(heldout_path) != pinned:
            errors.append("heldout.json changed: its SHA-256 is {}, pinned {} (the held-out set is never "
                          "edited)".format(sha256_file(heldout_path), pinned))
        else:
            notes.append("heldout.json matches the pinned SHA-256")
    elif heldout_path.exists():
        notes.append("heldout.json not pinned yet: set HELDOUT_MANIFEST_SHA256 in scripts/scan_recordings.py")
    heldout_ids = {s["id"] for s in manifests.get("heldout", {}).get("sessions", [])}
    dev = manifests.get("development")
    dev_ids = {s["id"] for s in (dev or {}).get("sessions", [])}
    if dev is not None:
        if "heldout" not in manifests:
            errors.append("development.json exists without a (valid) heldout.json lock")
        else:
            locked = parse_time(manifests["heldout"]["locked"])
            for s in dev["sessions"]:
                if parse_time(s["created"]) <= locked:
                    errors.append("development session {} was created before the held-out lock".format(s["id"]))
            for sid in sorted(dev_ids & heldout_ids):
                errors.append("session {} is in both manifests".format(sid))
            heldout_states = {s["facelets"] for s in manifests["heldout"]["sessions"]}
            for s in dev["sessions"]:
                if s["facelets"] in heldout_states:
                    errors.append("development session {} has a held-out cube state".format(s["id"]))
    errors += check_fixtures(spec, cli, dev_ids, heldout_ids, notes)
    return errors, notes


def check_fixtures(spec, cli, dev_ids, heldout_ids, notes):
    path, folder = fixtures_path(spec), fixtures_dir(spec)
    files = sorted(p.name for p in folder.glob("*" + FRAME_SUFFIX)) if folder.is_dir() else []
    if not path.exists():
        if files:
            return ["{} has frames but {} is missing".format(folder, path.name)]
        notes.append("recordings.json: no recording fixtures yet")
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except ValueError as e:
        return ["recordings.json: not JSON ({})".format(e)]
    entries = data.get("fixtures") if isinstance(data, dict) else None
    if not isinstance(entries, list) or data.get("format") != FORMAT:
        return ["recordings.json: needs \"format\": 1 and a \"fixtures\" list"]
    errors = []
    listed = set()
    cli_ok = Path(cli).is_file() and os.access(str(cli), os.X_OK)
    if entries and not cli_ok:
        errors.append("{} not found: build it (make core) to check the fixtures".format(cli))
    for n, e in enumerate(entries):
        name = e.get("file") if isinstance(e, dict) else None
        where = "fixture {}".format(name or n)
        if not isinstance(name, str):
            errors.append("{}: no file".format(where))
            continue
        listed.add(name)
        sid = e.get("session")
        if sid in heldout_ids:
            errors.append("{}: comes from held-out session {} (never allowed)".format(where, sid))
        elif sid not in dev_ids:
            errors.append("{}: session {} is not in development.json".format(where, sid))
        missing = [k for k in FIXTURE_KEYS if k not in e]
        if missing:
            errors.append("{}: missing {}".format(where, ", ".join(missing)))
            continue
        if e["face"] not in tuple(FACES) or len(e["letters"]) != 9 or set(e["letters"]) - set(FACES):
            errors.append("{}: face/letters malformed".format(where))
        p = folder / name
        if not p.is_file():
            errors.append("{}: file missing".format(where))
            continue
        data_bytes = p.read_bytes()
        if sha256_bytes(data_bytes) != e["sha256"]:
            errors.append("{}: SHA-256 differs from recordings.json".format(where))
            continue
        try:
            raw = inflate(data_bytes)
        except (zlib.error, ValueError) as ex:
            errors.append("{}: does not decompress ({})".format(where, ex))
            continue
        if len(raw) != nv12_size(e["width"], e["height"]):
            errors.append("{}: wrong NV12 size".format(where))
            continue
        if cli_ok:
            try:
                result = run_cli(cli, e, raw)
            except Failure as ex:
                errors.append("{}: {}".format(where, ex))
                continue
            expected = e["expect"].get("flags")
            if result.get("flags") != expected:
                errors.append("{}: flags {} but recordings.json expects {}".format(where, result.get("flags"), expected))
    for name in sorted(set(files) - listed):
        errors.append("{}: in {} but not in recordings.json".format(name, folder))
    notes.append("recordings.json: {} fixture(s){}".format(len(entries), " checked with " + str(cli) if cli_ok else ""))
    return errors


FIXTURE_KEYS = ("session", "source_file", "sha256", "width", "height", "rotation", "mirrored", "range",
                "matrix", "roi", "condition", "face", "letters", "expect")


def cmd_check(args):
    errors, notes = check(args.spec, args.cli, HELDOUT_MANIFEST_SHA256)
    for n in notes:
        print(n)
    if errors:
        raise Failure("recordings check failed:\n  " + "\n  ".join(errors))
    print("recordings check passed")
    return 0


def export_fixtures(root, spec, cli, frames):
    """Copies development frames into spec/fixtures/recordings; returns the exported names."""
    heldout = load_manifest(spec, "heldout", required=True)
    development = load_manifest(spec, "development", required=True)
    heldout_ids = {s["id"] for s in heldout["sessions"]}
    dev = {s["id"]: s for s in development["sessions"]}
    path = fixtures_path(spec)
    data = read_json(path) if path.exists() else {"format": FORMAT, "fixtures": []}
    exported = []
    for spec_frame in frames:
        sid, _, fname = spec_frame.partition("/")
        if sid in heldout_ids:
            raise Failure("{}: held-out frames are never exported".format(spec_frame))
        if sid not in dev:
            raise Failure("{}: session {} is not registered in development.json".format(spec_frame, sid))
        if not fname or fname == "session.json" or fname not in dev[sid]["files"]:
            raise Failure("{}: no such frame file in the registered session".format(spec_frame))
        folder = Path(root) / "development" / sid
        for name in ("session.json", fname):
            if not (folder / name).is_file() or sha256_file(folder / name) != dev[sid]["files"][name]:
                raise Failure("{}: local {} missing or changed since registration".format(spec_frame, name))
        session = json.loads((folder / "session.json").read_text(encoding="utf-8"))
        found = [(b, f) for b, f in iter_frames(session) if f.get("file") == fname]
        if len(found) != 1:
            raise Failure("{}: not listed once in session.json".format(spec_frame))
        burst, frame = found[0]
        compressed = (folder / fname).read_bytes()
        result = run_cli(cli, frame, inflate(compressed))
        out_name = "{}-{}".format(sid, fname)
        entry = {
            "file": out_name, "session": sid, "source_file": fname, "sha256": sha256_bytes(compressed),
            "width": frame["width"], "height": frame["height"], "rotation": frame["rotation"],
            "mirrored": frame["mirrored"], "range": frame["range"], "matrix": str(frame["matrix"]),
            "roi": frame.get("roi", [0, 0, 1, 1]), "condition": burst["condition"], "face": burst["face"],
            "letters": face_letters(session["facelets"], burst["face"]),
            "expect": {"flags": result.get("flags", [])},
        }
        fixtures_dir(spec).mkdir(parents=True, exist_ok=True)
        (fixtures_dir(spec) / out_name).write_bytes(compressed)
        data["fixtures"] = [e for e in data["fixtures"] if e.get("file") != out_name] + [entry]
        exported.append((out_name, entry["expect"]["flags"]))
    data["fixtures"].sort(key=lambda e: e["file"])
    write_json(path, data)
    return exported


def cmd_export_fixtures(args):
    for name, flags in export_fixtures(args.root, args.spec, args.cli, args.frame):
        print("exported {} (flags: {})".format(name, ", ".join(flags) or "none"))
    return 0


# ---------------------------------------------------------------------------------------------


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=default_root(),
                        help="local recordings folder (default $RUBIK_RECORDINGS or ~/RubikRecordings)")
    parser.add_argument("--spec", type=Path, default=DEFAULT_SPEC, help="the repository's spec folder")
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("pull", help="copy new sessions from the connected iPhone")
    p.add_argument("--device", help="devicectl device identifier (default: the one connected device)")
    p.add_argument("--bundle-id", help="app bundle ID (default: BUNDLE_ID_PREFIX.RubikSolver)")
    p.set_defaults(func=cmd_pull)
    sub.add_parser("list", help="sessions and coverage per set").set_defaults(func=cmd_list)
    p = sub.add_parser("correct", help="fix a session's labels before it is locked or registered")
    p.add_argument("session", help="session id")
    p.add_argument("--cube", help="cube label")
    p.add_argument("--kind", choices=KINDS)
    p.add_argument("--lighting", choices=LIGHTINGS)
    p.add_argument("--to-heldout", action="store_true", help="copy a trial session into the held-out set")
    p.add_argument("--to-development", action="store_true",
                   help="copy a trial session recorded after the lock into the development set")
    p.add_argument("--reason", required=True, help="recorded in the session's note")
    p.set_defaults(func=cmd_correct)
    p = sub.add_parser("lock-heldout", help="once: write spec/recordings/heldout.json")
    p.add_argument("--force-new", action="store_true",
                   help="replace an existing heldout.json that is neither pinned nor followed by development sessions")
    p.set_defaults(func=cmd_lock_heldout)
    sub.add_parser("register-development", help="add new development sessions").set_defaults(
        func=cmd_register_development)
    sub.add_parser("verify", help="local files match the manifests").set_defaults(func=cmd_verify)
    p = sub.add_parser("analyze", help="replay a trial or development session through the CLI")
    p.add_argument("session", help="session id")
    p.add_argument("--cli", type=Path, default=DEFAULT_CLI, help="the rubik CLI (default build/core/rubik)")
    p.set_defaults(func=cmd_analyze)
    p = sub.add_parser("check", help="CI: manifests, pin, fixtures")
    p.add_argument("--cli", type=Path, default=DEFAULT_CLI, help="the rubik CLI (default build/core/rubik)")
    p.set_defaults(func=cmd_check)
    p = sub.add_parser("export-fixtures", help="copy development frames into spec/fixtures/recordings")
    p.add_argument("--frame", action="append", required=True, metavar="SESSION_ID/FILE")
    p.add_argument("--cli", type=Path, default=DEFAULT_CLI, help="the rubik CLI (default build/core/rubik)")
    p.set_defaults(func=cmd_export_fixtures)
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except Failure as e:
        print("error: {}".format(e), file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as e:
        print("error: {} failed with status {}".format(" ".join(map(str, e.cmd[:4])), e.returncode), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
