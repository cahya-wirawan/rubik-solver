# Scan recordings: protocol and format (S3-05)

Camera recordings of real cubes, used to calibrate the scanner's thresholds and to measure
it. TDD §11 and §12: calibrate on development recordings, then evaluate on a held-out set
that was never used for tuning. The plan (M3 goal) adds: record the held-out set first.

## Rules

1. **The held-out set is recorded and locked before any development recording exists.**
   Locking writes `spec/recordings/heldout.json` (checksums of every file plus the ground
   truth). It is committed once and never edited; `scripts/scan_recordings.py` pins its
   SHA-256 and `make recordings-check` fails if it changes.
2. **Nothing is tuned on held-out data.** `scripts/calibrate_scan.py` reads only sessions
   listed in `spec/recordings/development.json` and refuses any held-out session. Held-out
   recordings are analysed only to report results (S3-10, release gates), never to choose a
   threshold, a distance or a fixture expectation.
3. **Development sessions are recorded after the lock.** `register-development` rejects a
   session created before `heldout.json`'s `locked` time.
4. **Recordings stay on the developer's Mac**, outside git (the repository is public and
   the pictures are taken at home). Default folder `~/RubikRecordings`, or `$RUBIK_RECORDINGS`.
   The repository holds the manifests and a small subset of development frames as
   fixtures (`spec/fixtures/recordings/`), each already cropped to the guide region.
5. **Ground truth comes from a scramble or is entered by hand**, never from the scanner.
   Either the recorder generates a random 25-move scramble, the cube is scrambled from solved
   by hand, and the core computes the expected state; or the cube is scrambled any way and
   its colours are entered face by face ("Enter colours"; `scramble` is then empty), and the
   core checks the state is legal, solvable and not solved before recording starts. Either
   way the expected state is confirmed face by face against the physical cube before each
   face is recorded, and a session with a face that does not match is discarded. The scripts
   check every session again with the independent oracle: the scramble must give exactly the
   recorded state, and a state entered by hand must be legal and scrambled.
6. **A cube state may be reused, but never across the held-out/development line.** To save
   scrambling, a session can keep the state of an earlier session of the same cube
   ("Same state as an earlier session" in the recorder): held-out sessions may keep a trial
   or held-out state, development sessions only a development state. A development session
   with a held-out state would let calibration see the held-out pictures' sticker layout;
   `register-development` rejects it and `make recordings-check` fails on it. In practice:
   scramble once per cube for the held-out set and once more per cube for development.
7. **Only labels may be corrected, and only before the lock or registration.**
   `scan_recordings.py correct` changes a session's cube label, kind or lighting, and can copy
   a trial session recorded under "Trial" by mistake into the set it was meant for: into the
   held-out set before the lock if it was never analysed or used for tuning
   (`--to-heldout`), or into the development set if it was recorded after the lock with a
   state that is not a held-out state (`--to-development`, rules 3 and 6). Pictures, scramble and ground truth never change; the
   session's `note` records each change with its reason, and the `session.json` as recorded is
   kept in `<root>/.originals/`. A session copied into the held-out set is held-out data from
   then on, its trial copy included: `analyze` refuses it.

## Sets

A third set, `trial`, is for trying the recorder and the scripts: its sessions are pulled,
listed and analysed (`analyze`), but never locked, registered, calibrated on or exported
(rule 7 is the one exception: a session recorded under "Trial" by mistake).
The recorder starts in `trial`; switch to the real set deliberately.

Cubes are labelled A, B, C, D… (a sticker on the box or a note; the label goes into each
session). Use at least four cubes of different kinds: stickered, stickerless, tiled,
different shades.

Lighting setups (one per session):

| `lighting` | Meaning |
| --- | --- |
| `daylight` | Daytime, near a window, no direct sun on the cube |
| `warm-lamp` | Evening, indoor warm lamp(s) |
| `cool-ceiling` | Overhead cool-white LED or fluorescent light |

| Set | Sessions | Content |
| --- | --- | --- |
| Held-out | 12: each cube × each lighting | Six faces, one `normal` burst each |
| Development | 12: each cube × each lighting | Six faces, one `normal` burst each; in at least one session per cube also the six condition bursts below |

Each cube needs one scramble per set (rule 6): record its three lighting sessions with the
same state, keeping the cube untouched in between. Keep the phone at a
natural scanning distance (the face filling most of the guide), hand-held.

Condition bursts (development only), each on any face, to calibrate the quality flags:

| `condition` | How | Flag it calibrates |
| --- | --- | --- |
| `normal` | Steady, well framed | none (the negative class for every flag) |
| `dim` | Lights off or the cube in shadow so the preview looks dark | `low_light` |
| `glare` | Tilt the face to catch a light reflection on stickers | `glare` |
| `motion` | Move the phone during the burst | `blur` |
| `far` | Hold the cube so the face fills about a third of the guide | `too_small` |
| `angled` | Turn the face about 60° away from the camera | `skewed` |
| `clipped` | Let one edge of the face go past the guide | `clipped` |

## Session flow (Settings › Developer › Scan recorder, Debug builds)

1. Choose the set, cube label and kind, lighting, optional note.
2. Scramble: the screen shows 25 moves. Start from a solved cube held with the U centre
   (white on a standard cube) on top and the F centre (green) towards you, apply the moves,
   and confirm. Or, under "Same state as an earlier session", pick a session of the same
   cube (allowed sets only, rule 6) and leave the cube as it is.
3. Faces in scan order `F R B L U D` (TDD §7.1). For each face the screen shows the
   expected 3×3 (letters and default colours) and how to hold the cube:
   - F: U on top, F towards the camera.
   - R, B, L: turn the whole cube a quarter to the left each time, U staying on top.
   - U: back to F, then tip the top towards you (B is now at the top of the picture).
   - D: back to F, then tip the bottom towards you (F is now at the top of the picture).
   Tap **Matches – record** only if the physical face matches; the recorder then saves a
   burst of 6 analysed frames (about half a second). **Doesn't match** discards the session.
4. Development sessions may add condition bursts (step "Conditions").
5. **Save** writes the session; pull it to the Mac with `scripts/scan_recordings.py pull`.

## Commands

```sh
python3 scripts/scan_recordings.py pull                 # copy new sessions from the iPhone
python3 scripts/scan_recordings.py list                 # sessions, coverage per set
python3 scripts/scan_recordings.py correct ID ...       # fix labels before the lock (rule 7)
python3 scripts/scan_recordings.py lock-heldout         # once: writes spec/recordings/heldout.json
python3 scripts/scan_recordings.py register-development # adds new development sessions
python3 scripts/scan_recordings.py verify               # local files match the manifests
python3 scripts/scan_recordings.py analyze ID           # replay a trial/development session, next to the live result
python3 scripts/calibrate_scan.py [--write]             # thresholds from development data only
python3 scripts/evaluate_scan.py [--write-fixture]      # colour classification accuracy (S3-03, D-018)
python3 scripts/evaluate_scan.py --stability           # frame-to-frame stability for auto-capture (S3-08, D-019)
python3 scripts/scan_recordings.py export-fixtures ...  # copy chosen development frames into spec/fixtures
make recordings-check                                   # manifests, pin, fixtures (CI)
```

## Format (version 1)

On the iPhone: `Documents/recordings/<set>/<id>/`; on the Mac: `<root>/<set>/<id>/`, where
`<set>` is `heldout`, `development` or `trial` and `<id>` is `YYYYMMDD-HHMMSS-xxxx` (UTC, 4 random
hex digits).

### `session.json`

```json
{
  "format": 1,
  "id": "20261212-153012-a3f9",
  "set": "heldout",
  "created": "2026-12-12T15:30:12Z",
  "device": {"model": "iPhone15,2", "system": "27.2.1", "app": "0.0.0 (176)"},
  "cube": {"label": "A", "kind": "stickered"},
  "lighting": "daylight",
  "note": "",
  "scramble": "R U2 F' ... (empty when the colours were entered by hand)",
  "facelets": "54 letters URFDLB: the state after the scramble, or as entered (ground truth)",
  "bursts": [
    {
      "face": "F",
      "condition": "normal",
      "verified": true,
      "capture": {"iso": 64.0, "exposure_ms": 16.6, "white_balance": [2.01, 1.0, 1.72],
                  "lens_position": 0.82, "torch": false, "locked": false},
      "frames": [
        {
          "file": "F-normal-0.nv12.deflate",
          "time": 12.533,
          "width": 864, "height": 864,
          "source": {"width": 1920, "height": 1080, "crop": [528, 108, 864, 864]},
          "rotation": 90, "mirrored": false, "range": "full", "matrix": "709",
          "roi": [0, 0, 1, 1],
          "live": {"quality": 0, "grid_found": true}
        }
      ]
    }
  ]
}
```

- `cube.kind`: `stickered`, `stickerless`, `tiled` or `other`. `condition`: one of the table
  above; held-out sessions contain only `normal`. `face`: `U R F D L B`. A complete session
  has exactly one `normal` burst per face, each `verified`.
- `time`: seconds since the session started. `capture`: the camera's state when the burst
  started (`white_balance`: device gains R, G, B; `locked`: exposure, white balance and focus
  locked).
- `rotation`, `mirrored`: as `rubik_frame` (clockwise degrees that turn the stored frame
  upright). `range`: `full` or `video`; `matrix`: `601` or `709`. `roi`: the guide region
  in the upright stored frame (fractions); the recorder crops to the guide, so it is the
  whole frame. `source.crop`: where the stored frame was cut from the sensor frame
  (`x, y, width, height` in sensor pixels, all even).
- `live`: what the app's live analysis reported for this frame, for comparison only.

### Frame files (`*.nv12.deflate`)

The cropped frame as tightly packed NV12: `width × height` luma bytes, then interleaved
Cb, Cr bytes at half resolution (`(width+1)/2 × (height+1)/2` pairs), no padding; the whole
compressed with raw DEFLATE (RFC 1951, no zlib header: Apple's `NSData.compressed(using:
.zlib)`; Python `zlib.decompress(data, -15)`). Decompressed, it is what
`rubik analyze FILE --nv12 WxH --range R --matrix M --rotation N` reads.

### Manifests (`spec/recordings/*.json`)

```json
{
  "format": 1,
  "set": "heldout",
  "locked": "2026-12-14T10:00:00Z",
  "sessions": [
    {"id": "...", "created": "...", "cube": {"label": "A", "kind": "stickered"},
     "lighting": "daylight", "facelets": "...",
     "files": {"session.json": "sha256 hex", "F-normal-0.nv12.deflate": "sha256 hex"}}
  ]
}
```

`development.json` has `"set": "development"` and `"registered"` (time of the last
registration) instead of `locked`; its sessions are only ever added. Registration is all or
nothing: one rejected local session blocks it until fixed or removed.

Checksums cover every file in the session folder except hidden ones (`.DS_Store`);
subfolders are an error. `lock-heldout --force-new` replaces `heldout.json` only while it is
not pinned and no `development.json` exists.

### Recording fixtures (`spec/fixtures/recordings.json`)

`{"format": 1, "fixtures": [...]}`, one entry per file in `spec/fixtures/recordings/`
(written by `export-fixtures`, never by hand): source `session` and `file`, `sha256`, the
frame fields (`width`, `height`, `rotation`, `mirrored`, `range`, `matrix`, `roi`), `face`,
`condition`, the face's nine ground-truth `letters`, and `expect.flags`, the flags the CLI
gave when exported. `make recordings-check` replays each and requires the same flags, and
fails on a fixture from a held-out session or a file not listed.
