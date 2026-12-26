# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html)
as described in [docs/VERSIONING.md](docs/VERSIONING.md).

## [Unreleased]

### Added

- Scan centre check (D-021): auto-capture waits when the centre clearly has another face's
  colour (e.g. "This face has the Blue centre, not Green") and says when red and orange look
  swapped; the shutter keeps the face and turns the check off for that scan. C API 0.12.0
  `rubik_check_centre`, CLI `rubik check-centre`, `RubikCore.checkCentre`.
- Review of a scanned cube (S3-09, #54):
  - **Uncertain stickers:** stickers the scan left unresolved get a dashed ring and a
    question mark, with a note and a VoiceOver count per face. A marker goes away once the
    sticker is changed.
  - **Tapping a face** offers *Rescan this face* or *Edit colours by hand*. A rescan captures
    only that face and replaces its nine stickers; the other faces keep exactly what the
    draft has, including fixes applied.
  - **Guided fixes** rank by the scan's confidence.
  - **Saved with the draft:** the captured faces (cell colours and grid corners, no
    pictures) are saved next to the store, so a scan survives the app being closed. *Delete
    all data* removes them.

- Auto-capture and camera permission (S3-08, #53, D-019):
  - **Auto-capture:** a face is captured once five usable frames in a row are each steady
    with the one before (`rubik_frames_stable`, C API 0.11.0, calibrated on the development
    recordings). It only captures a face whose centre isn't already captured.
  - **Locking:** the first capture locks exposure, white balance and focus for the scan.
  - **Prompts:** new "Hold the cube steady" and "already captured" prompts.
  - **Settings:** a switch turns auto-capture off; the shutter stays.
  - **Permission:** before the camera permission prompt, one sentence says the pictures are
    analysed on the device and never stored or sent. A denied camera offers the face editor
    and Open settings.
  - **Measuring:** `rubik stability` and `scripts/evaluate_scan.py --stability` measure it.

- Scan screen (S3-07, #52): Solve home's new **Scan** action opens the back camera with a
  guide square. The screen shows:
  - live tentative colours with glyphs on the detected grid, from `rubik_preview_face` (C
    API 0.10.0) against the centres captured so far;
  - a one-line prompt for each frame quality flag;
  - coaching for each face in the order F R B L U D;
  - a net that fills as faces are captured;
  - a torch, a shutter and redo-last-face.
  
  After six faces, `rubik_build_state` makes the draft and review opens. A capture plays a
  medium haptic and an optional shutter sound. Debug builds simulate the camera with
  `-scan-simulate MODE` for the simulator and UI tests.

- Scan state (S3-04, #49): `rubik_build_state` (C API 0.9.0) turns six captured faces into
  facelets with per-sticker confidence, runner-up colour, unresolved stickers and a warning
  when the same face was captured twice; `RubikCore.buildState` in Swift and
  `rubik build-state` on the CLI. Passing its confidence to `rubik_suggest_fixes` makes a
  seeded misread the top guided fix in all 1,056 seeded cases on the development recordings
  (target 80%).

- Colour classification (S3-03, #48, D-018): every sticker takes the colour of the nearest
  centre in CIEDE2000, with a confidence; ambiguous or distant readings stay unresolved.
  `rubik classify` on the CLI and `scripts/evaluate_scan.py` measure it on the development
  recordings: 22 of 22 sessions exact (target 95%).

### Fixed

- Scan overlay: no longer shows orange stickers as red (or any colour as a neighbour) before
  that colour's centre is captured; such stickers stay unknown until then (D-018 update). On
  the development recordings the overlay showed 60 wrong colours in capture order, now none.
- 3D player on ProMotion (120 Hz) iPhones: it no longer falls back to the flat net as "not
  smooth enough". The frame check took 1/120 s as the budget while iOS runs the app at 60 frames
  a second, so every frame counted as late; the budget is now 60 Hz (TDD §10.1).
- Scan grid finder (#148): finds the face on 98% of the development recordings' normal frames
  (was 77%), including glitter stickers, stickerless cubes and faces filling only a third of
  the guide. Stickers are also looked for at half size with a median filter, and the lattice
  takes the spacing that fits the most sticker centres, so stickers two cells apart line up.
  Thresholds recalibrated: too_small and skew_aspect are now calibrated, skew_angle_deg stays
  at 40 because skew_aspect alone catches every angled frame.

### Changed

- The player never switches from the 3D cube to the flat net by itself during a solve (D-020).
  The 3D setting and the device decide the view before the player opens.
- Solved screen: shows the finished cube under the move count, as the player showed it (3D,
  which can be turned or show its hidden faces, or the net when 3D is off).
- Frame quality thresholds calibrated on 22 development recordings of four cubes in three
  lights (S3-05, #50): low_light 0.25, blur 0.02007, glare 0.14, clipped -0.041. too_small
  and skew keep their synthetic values because the grid is not found on far or angled faces.
  11 development frames are fixtures in `spec/fixtures/recordings/`, and the synthetic
  `clipped` scene is moved further past the guide.

- Scan recorder: keeps the last set instead of starting every session in Trial, and fills in
  a cube's kind from its most recent session (S3-05, #50).

- D-003 and D-005 decided on the iPhone 14 Pro results, since no A13 iPhone is available
  (S0-03 #3, S0-06 #6): port min2phase_rust to C++ in S1-05, and keep the 3D player for M2.
  The oldest-iPhone checks move to before the M1 submission (solver) and the start of M2
  (renderer).
- D-003 licence question settled (S0-03, #3): the min2phase_rust port relies on its MIT
  licence without a legal opinion, keeping the copyright notice and licence text in the
  ported files and on the licence screen. The run on the oldest supported iPhone is still
  open.
- First on-device solver benchmark recorded in D-003 (S0-03, #3): on an iPhone 14 Pro,
  min2phase_rust builds its tables in 26 ms and solves random states at p95 2.5 ms with a
  21-move limit; all 2,048 solutions verified by the oracle. `tools/solver-eval/ios/run.sh`
  runs the same benchmark on a connected iPhone. The run on the oldest supported iPhone is
  still open.
- First on-device renderer spike run recorded in D-005 (S0-06, #6): on an iPhone 14 Pro,
  99.0–99.3% of frames within 16.7 ms over three runs. The run on the oldest supported
  iPhone, which decides D-005, is still open.
- S0-08 decisions recorded (#8, D-006 to D-010): minimum iOS 26 (deployment target raised
  from 16.0 in `ios/project.yml` and `Package.swift`), iPhone only for M1, English and German
  at launch, rated 4+ for a general audience outside the Kids category, and M1 free with no
  purchases, with a one-time unlock for later milestones decided after M1.

### Added

- `scan_recordings.py correct --to-development` moves a session recorded under "Trial" by
  mistake into the development set, if it was recorded after the held-out lock with a state
  that is not a held-out state (S3-05, #50).

- Scan recorder: "Enter colours" as an alternative to the generated scramble (S3-05, #50). The
  core checks the entered state before recording, and `scan_recordings.py` now checks every
  session's ground truth with the oracle (scramble → state, or a legal entered state).

- Held-out scan recordings locked (S3-05, #50): 16 sessions, four cubes under daylight, a warm
  lamp and a cool ceiling light, in `spec/recordings/heldout.json` (checksums and ground
  truth; pinned). `scan_recordings.py correct` fixes a session's labels before the lock and
  can move a session recorded under "Trial" by mistake into the held-out set.

- Scan recorder: a session can keep the cube state of an earlier session of the same cube,
  so each cube is scrambled once per set (S3-05, #50). Held-out sessions may reuse trial or
  held-out states, development sessions only development states; `register-development` and
  `make recordings-check` reject a development session with a held-out state.

- Scan recordings tooling (S3-05, #50; protocol and format in `docs/scan-recordings.md`):
  a Debug-only scan recorder (Settings › Developer) that records bursts of guide-cropped
  camera frames per face against a scramble's ground truth; `scripts/scan_recordings.py`
  (pull, list, lock the held-out set, register development sessions, verify, analyze,
  export fixtures, CI check) and `scripts/calibrate_scan.py` (frame thresholds from
  development recordings only; refuses held-out data). `make recordings-check` runs in CI.
  The core reports the measure behind each quality flag (`FrameMeasures`), `rubik analyze`
  reads raw NV12 frames and prints JSON, and `spec/scan/frame-thresholds.json` records where
  the thresholds come from (a core test keeps it equal to `FrameThresholds`).

- Settings shows the app version and build number, e.g. "0.2.0 (412)", taken from
  `VERSION` and `CFBundleVersion`. Builds made in Xcode without `make` now get build number 1
  instead of none (`CURRENT_PROJECT_VERSION` default in `ios/Config/Base.xcconfig`).

- Camera pipeline (S3-06, #51): `ios/RubikSolver/Scan/CameraPipeline.swift` runs the back
  camera at 1080p/30 fps in full-range 4:2:0, analyses at most 15 frames per second with
  `RubikCore.analyzeFrame` off the main thread, drops late frames instead of queueing them,
  follows device rotation, locks exposure, white balance and focus on request, drives the
  torch, and recovers from interruptions and media-services resets. Debug builds add a
  Developer › Camera pipeline screen and the `-camera-soak MINUTES` launch argument, which
  writes a leak report to `Documents/camera-soak.json`.

- Frame analysis for the camera scan (S3-02, #47, TDD §7.1 step 2): `rubik_analyze_frame`
  (C API 0.8.0) finds a cube face's 3x3 grid in the guide region of one camera frame (BGRA,
  RGBA, or YUV 4:2:0 with any strides, video or full range, BT.601 or BT.709; sensor rotation
  and front-camera mirroring), rectifies it, samples each cell in CIELAB (the centre on a
  ring around a logo, without glare or outliers), and flags no grid, low light, glare, blur,
  clipped, too small and skewed frames. Swift: `RubikCore.analyzeFrame(_:rotation:mirrored:guide:)`
  on a `CVPixelBuffer`; CLI: `rubik analyze IMAGE.ppm`. The 33 hand-written scenes in
  `spec/fixtures/frames.txt` cover rotation, mirroring, formats and strides, glare and blur.
  Thresholds are provisional until the scan recordings (S3-05). About 5 ms per 1080p frame
  (Release, M2 Pro).
- OpenCV 4.14.0 for the camera scanner (S3-01, #46, decision D-017): `make opencv` builds
  only `core` and `imgproc` from a pinned commit into `deps/opencv` (host package for CMake,
  xcframework for the Swift package and the app), CI caches it, and `core/src/vision.h`
  wraps it (`rubik opencv` prints the version and modules). The app stays at 0.9 MB
  compressed; with all of OpenCV force-loaded (`make opencv-size`) it would be 3.3 MB,
  against the 75 MB budget. Its licence is on the licence screen.
- Landscape layout (S2-09, #44, TDD §3.5): on a phone in landscape the player puts the cube
  beside the move, scrubber and controls, and the face editor puts the navigator beside the
  large face and palette. The layout switches in place, so the step, the 3D view (orbit,
  hidden faces) and the editor's face and colour survive rotation. No orientation lock.
  `LandscapeUITests` rotates the simulator in both screens.
- At accessibility text sizes the player's Previous, Play and Next buttons stack instead of
  sharing a row, where the labels were squeezed to one letter per line.
- "My cube doesn't match" recovery (S2-08, #43, TDD §8): from the player, a sheet shows the
  expected state at the current step as a net with the grip, **Go back one move** to find the
  last point that matches, and **Enter my cube as it is now**, which opens the face editor on
  the expected state so only the differing stickers need changing; solving it is a new solve.
  Session spec version 6: `mismatch` carries those facelets and goes to entry with a
  `recovery` draft (previously it returned to review with the original cube).

- History export and import (S2-07, #42, TDD §9): **Settings › Data › Export history as JSON / as CSV** shares
  the history as JSON (which can be imported again) or CSV (for spreadsheets, with formulas
  defused); **Import history** reads a JSON export. Imports are untrusted input: the file
  size, record count and every field are bounded and typed, unknown keys are rejected, and a
  record is kept only if the core finds its states legal and its moves replay to the target.
  Records already present are skipped. Format `rubik-solver-history` version 1
  (`RubikPersistence/HistoryExport.swift`); an export imported into a fresh store restores
  the history exactly.

- Haptics and sound (S2-06, #41, TDD §3.4): a light tick on each committed move, a warning
  pattern when validation fails, a success pattern when solved; a soft click and a short
  chime when **Settings › Sound and haptics › Sounds** is on (off by default). Haptics have
  their own switch and follow the system haptics setting; sounds use the ambient audio
  session, so the silent switch mutes them. The sounds are synthesized by
  `scripts/make_sounds.py` (`make sounds`, checked current by `make tokens-check`).

- Hands-free playback (S2-05, #40, TDD §8): **Play** in the player advances by itself after
  each turn plus a pause of 1 to 5 s (**Settings › Playback**), stops when the app loses
  focus and stays stopped; **Tap anywhere for the next move** and **Speak each move**
  (on-device speech, no permission; VoiceOver users already hear each move) are opt-in
  settings. `HandsFreeUITests` covers autoplay to the end, the pause in the background, and
  tap anywhere. The accessibility audit checks Settings twice (top and scrolled) and skips
  Dynamic Type findings on rows clipped at the edges of the scrolled area.

- Player with the 3D cube, part 2 (S2-02, #37, TDD §3.3, §3.4): an accent arrow on the turning
  layer — curved on the face when it faces the viewer, around the layer otherwise (L, D, B) —
  hidden while a turn plays; playback speed 0.5× to 3× in the player menu and in the new
  **Settings › Playback** section (with the S2-01 switch for the 3D cube), scaling the
  280/400 ms turns. A test pins every arrow of
  the 18 moves to the turn the renderer replays, which the oracle fixtures pin to the cube.

- 3D cube in the player (S2-01, #36, TDD §3.3): RealityKit in non-AR mode, three-quarter view
  of U, F and R. Each step animates the turning layer (280 ms quarter, 400 ms half, instant
  with Reduce Motion), then paints the state the core committed, so the picture never drifts.
  Drag or the two buttons turn the view; **Show hidden faces** turns it to D, L and B. If turns
  keep missing the frame budget (TDD §10.1) the player switches to the flat net once and says
  so (the setting to turn 3D back on comes with S2-02). Tests pin painting and
  turning to the oracle fixtures and the hidden-faces view; screen state 26.

- Guided-fix screen and unsolvable-cube assistant (S2-04, #39, TDD §7.2):
  - A failed review lists up to three suggested fixes, each with its text, a before and after
    preview of the faces it changes, and Apply. Applying one is a normal edit (new revision),
    after which the cube is checked again: a single wrong sticker is fixed in one tap. When no
    fix stands out (e.g. a flipped edge), the screen says so instead of listing guesses.
  - "My cube really looks like this" on a twist, flip or parity failure opens the assistant:
    the physical correction, the suggested piece highlighted, and "I've corrected my cube",
    which updates the entry to match.
  - Session spec version 5 adds `review.edit` (with a conformance vector).
  - UI tests `GuidedFixUITests`; screen states 24 and 25; the assistant joins the audit walk.

- Guided fixes and the unsolvable-cube assistant in the core (S2-03, #38, TDD §7.2):
  - `rubik_suggest_fixes` ranks up to three edits (one recolour, a swap of two stickers, or a
    face-grid rotation) that each make an invalid cube legal, by scan confidence when given,
    then fewest stickers changed. `tied_count` says when no suggestion stands out.
  - `rubik_explain_unsolvable` states the physical corrections (twist a corner, flip an edge,
    swap two edges) for a cube that fails only on twist, flip or parity.
  - C API 0.7.0. Swift: `RubikCore.suggestFixes`, `RubikCore.explainUnsolvable`.
  - Invalid-state corpus `spec/fixtures/fix-corpus.txt` (oracle-generated, 300 seeded errors):
    every suggestion is legal and the seeded error is always among the suggestions, or tied
    with them when ambiguous; 285 rank first. CLI `rubik fixes`, `rubik explain`,
    `rubik fix-bench` (p95 0.2 ms on a Mac; nightly with `make solver-corpus`).

- Release preparation for M1 (S1-26, #35, partial):
  - **Settings › Data › Open-source licences** shows every bundled `licenses/*.txt` in full.
  - `make privacy-check` (also in CI) checks that the privacy manifest declares exactly the
    required-reason APIs the sources use.
  - `make size-check` measures a Release device build. On 2026-12-10 it was 0.7 MB
    compressed, against the 75 MB budget.
  - `docs/m1-submission.md` covers the manual pass (S1-24), the TestFlight beta (S1-25) and
    the App Store metadata draft, which need the paid enrolment and people.

- Main-flow UI test and CI screenshots (S1-23, #32): `MainFlowUITests` types a scramble with
  the keypad, solves it, follows every move to Solved, and finds the solve in History. CI
  runs it and the both-theme screen-state captures with every PR, and uploads the result
  bundle, screenshots included, as the `ios-tests-xcresult` artifact (kept 14 days).
  `make ios RESULT_BUNDLE=path` keeps the bundle locally.

- Remaining screens and states, app icon, store screenshots (S1-22, #31):
  - `ScreenStatesUITests` reaches and captures every release 1 screen with its empty and
    failure states, in light and dark (`docs/screens.md`).
  - Solve home shows a banner when storage can't be opened. Debug `-ui-test-store-fail`
    drills it.
  - The app icon is drawn from the tokens by `scripts/make_app_icon.swift`
    (`make app-icon`).
  - `make store-screenshots` writes all captures from a 6.9-inch simulator.

### Fixed

- The app supports every interface orientation, upside-down portrait included (TDD §3.5:
  never lock orientation); Xcode warned that all orientations must be supported. Face ID
  iPhones never rotate upside down, so nothing changes there.

- Frame analysis rounds the guide region to whole pixels and samples relative to it (S3-05,
  #50). The float guide fractions missed whole pixels (0.45f × 1920 = 863.99998), so the
  live analysis on the phone and the replay of a recording cropped to the guide disagreed
  on 14 of 144 frames of the first trial recordings; they are now identical (core test).

- Release builds failed to compile after S3-06: the app entry referred to the Debug-only
  camera soak screen. CI now also builds the Release configuration for devices
  (`make release-build`) on every PR.

- `make ios-build` (generic simulator destination) failed to link after S3-02, since the
  OpenCV xcframework is arm64 only; the project now excludes x86_64 for simulator SDKs
  (S3-06, #51).

- Licence names on the open-source licences screen grow with Dynamic Type (the list's
  default header style did not, per the accessibility audit).
- Primary buttons use `onAccent` text. SwiftUI's prominent style drew white on the dark
  theme's light accent, about 2:1.

- State restoration (S1-21, #30, TDD §5.2):
  - After backgrounding or process death, the app returns to the same screen and draft.
  - On launch the stored state is loaded and `restored` is sent: a solve restarts under a
    new request ID, and review validates again.
  - The whole state is stored when the app leaves the foreground. A draft written by a
    newer session spec is not restored.
  - Session spec version 4 adds `review.restored`.

- Accessibility baseline (S1-20, #29, TDD §4):
  - `AccessibilityUITests` runs XCTest's accessibility audit on every release 1 screen, at
    the default and the largest text size. The skipped checks and the manual checks left
    for S1-24 are listed in `docs/accessibility.md`.
  - Fixes from the audit: Solved and Solving scroll instead of clipping at large text sizes,
    keypad labels use the primary text colour, the face label drawn inside the editor's
    centre sticker is gone (VoiceOver already names it), and the Settings explanations are
    rows rather than section footers.

- Settings › Cube (S1-19, #28, TDD §2.3, §4): **Symbols on stickers** (the glyph overlay, on
  by default, also offered on the first coach step) and the instruction style (Sentences or
  Notation). Palette chips, the grip reminder and the coach always show glyphs. UI tests
  show that both settings persist across launches and take effect; theme was covered in
  S1-09.

- Solved screen, History and delete-all (S1-18, #27, TDD §2.3, §9):
  - Solved has a short celebration (a static badge with Reduce Motion) and a success haptic.
    It confirms the solve was saved (or says it wasn't), and offers **Share solution** as
    text with no identifiers.
  - History lists saved solves with source, date, method and move count. Tap to replay,
    swipe to delete. Replay uses the player's parts without touching the unfinished draft.
    The empty state offers the demo cube.
  - Settings › Data › **Delete all data**, with confirmation, removes every record and the
    draft.
  - `SolveStore` is `@Observable`, with a `recordsRevision` counter.
  - Debug `-ui-test-store NAME [-ui-test-reset-store]` keeps a store across relaunches, so
    a UI test can show that a saved solve replays after a restart.

### Fixed

- The strings generator now escapes newlines and tabs in Swift literals.

- 2D net player (S1-17, #26, TDD §4, §8):
  - Each move shows as an arrow, a sentence naming the face and its colour ("Turn the right
    face (Red) up"), and notation. A Sentences/Notation style is kept in `player.style`, and
    VoiceOver reads and announces the sentence.
  - A grip reminder ("White on top, Green in front", with glyphs) is shown, and asks the
    user to check their grip again after a 30 s pause or a return from the background.
  - The turning face is marked on the net. A scrubber has one tick per move, the move list
    can be tapped to seek, and a notation glossary lists all 18 moves. The screen stays awake
    while the player is shown.
  - `MoveInstructionTests` checks that sentence, notation and core replay agree for all 18
    moves.

- Solving state (S1-16, #25, TDD §2.3): the cube pulses while the search runs (a plain spinner with
  Reduce Motion), "Still working" appears and is announced after 1 s, and Cancel returns
  to review. Runner tests show that a result for a cancelled or superseded request is
  dropped, even if it arrives while a newer search is still running, and that retrying after
  a timeout uses the longer budget. Debug `-solver-delay-ms N` delays the fault solver.

- Review and failure messages (S1-15, #24, TDD §2.3–2.4):
  - Review shows the six faces with the core's validation result. A valid cube offers
    **Solve**; an invalid one shows the §2.4 title, explanation and action, and highlights
    the stickers involved.
  - Release 1 rows: too many of a colour, incomplete cube, impossible piece, unsolvable by
    turning, solver out of time (retry with more time or cancel), solver data needs repair
    (repair, help), and internal error (try again, copy a diagnostic ID). Guided fixes
    come in a later milestone.
  - `SessionRunner` takes a `CubeSolver`. Debug builds accept `-solver-fault OUTCOME` and
    `-ui-test-draft FACELETS`, and UI tests use them to reach every row.

- Notation entry (S1-14, #23, TDD §2.3):
  - **Type a scramble** on Solve home opens a text field with paste and a keypad of the 18
    moves plus delete-last-move.
  - Every change goes through the core parser. A malformed token is underlined, with a
    reason that names it (unknown, bad turn, wide, slice, rotation, too many).
  - The preview net holds the state after the last valid prefix, and each valid change is a
    session edit.
  - The Swift `NotationRejection` exposes the token's byte offset and `validPrefix(of:)`.
- Face editor (S1-13, #22, TDD §2.3):
  - **Enter colours** on Solve home opens one large face at a time, with 76 pt stickers.
    The centre is fixed and labelled.
  - The palette chips show a glyph, the colour name and a count out of 9. A count above nine
    is flagged as you type.
  - The mini net is the face navigator. There are rotate-face and clear-face controls, and a
    hint on how to hold the cube for each face.
  - VoiceOver reads each sticker as "{face}, row {r}, column {c}, {colour}", and rows are
    navigable.
  - Every change is a persisted session edit; Close keeps the draft for the resume card.
  - The three-step entry coach appears the first time; Settings › Show entry tips again
    replays it.
  - Session spec version 3 adds `leave` (`entry.leave`, `review.leave`).
- Solve home, first run and demo cube (S1-12, #21, TDD §2.2–2.3):
  - The Solve tab follows the session controller's screen.
  - Home has a slowly orbiting 3D cube (still under Reduce Motion), **Try a demo cube**
    (one tap to the player), a resume card for an unfinished draft (continue or discard),
    and the last three solves.
  - First versions of the solving, player and solved screens, and a 2D cube net where
    every sticker has a glyph and VoiceOver names each face's colours.
  - Session spec version 2 adds `home.discard`.
  - The string generator emits typed functions for format strings (e.g.
    `Strings.playerProgress(_:_:)`); English must not use positional specifiers.
- Local persistence with Core Data (S1-11, #20, TDD §9):
  - A new `RubikPersistence` Swift target stores `SolveRecord`s and the in-progress draft
    (the session state as JSON). It also serves as the session runner's store.
  - The schema is built in code and versioned: version 1 is recorded in the store's
    metadata. Migration runs one version at a time with inferred mappings.
  - Tests migrate a version-1 store to a dummy version 2 with all data intact, and refuse a
    store written by a newer schema without damaging it.
  - The app opens the store at launch (`-in-memory-store` for UI tests). If the store can't
    be opened, the app keeps solving without saving.
- Session controller as an explicit state machine (S1-10, #19, TDD §5.2):
  - `spec/session/session-spec.json` (version 1) defines the screens, events, effects and
    22 named transitions.
  - `spec/session/vectors.json` holds 9 hand-written conformance vectors, covering stale
    validation and solve results after edits, cancels, resets, superseding requests and
    restoration.
  - The Swift package gains a `RubikSession` target: a pure `SessionController.reduce`, plus a
    `SessionRunner` that executes the effects through `RubikCore`.
  - Tests run every vector and fail if any spec transition is uncovered.
  - A Debug developer screen drives the controller by hand.
- Solver falls back to 22 moves (D-016). If no solution of at most 21 moves turns up in 3/4
  of the budget, the rest of the budget goes to a 22-move search, so a position like "every
  corner twisted, every edge flipped" (2.5 s at 21 moves) is solved in 1.5 s instead of
  timing out.
  - C API 0.6.0 appends `fallback_length` to `rubik_solve_request`.
  - Swift `solve(fallbackLength:)` defaults to 22.
  - `rubik solve --fallback-length N`; the corpus benchmark uses 22 and reports fallbacks.
- C API 0.5.0 and async Swift wrapper for moves and solving (S1-08, #17):
  - New C calls: `rubik_apply_moves`, `rubik_solve` (with a `rubik_cancel_token` handle), and
    `rubik_prepare_solver` (prepare or repair the tables). New status
    `RUBIK_STATUS_INVALID_STATE`.
  - Swift: `RubikCore.parseMoves`, `applyMoves`, `solve` (async, on a background queue; task
    cancellation stops the search) and `prepareSolver`.
  - Wrapper tests cover every status code and solve outcome.
  - The bridge spike screen can scramble and solve.
- Solver corpus and nightly benchmark (S1-07, #16): `spec/fixtures/solver-corpus.txt`, generated
  by the oracle, holds 1,000 uniformly sampled legal states plus near-solved, hard and
  target-state groups (TDD §12). `make solver-corpus` solves it with the Release CLI, replays
  every solution with the oracle, and reports p50/p95/p99, HTM and timeouts per group; it fails
  on any failure, replay mismatch, or more than 0.1% uniform timeouts. `nightly.yml` runs it
  every night with GCC and Clang and puts the table in the job summary. `rubik solve-batch`
  accepts an optional target column.
- Solver table integrity (S1-06, #15, D-011): tables are generated in memory on first use
  and verified before use (format version 1, generator ID, coordinate bounds, and a pinned
  FNV-1a 64 checksum over every value). A missing or corrupt build gives the recoverable
  `tables_unavailable` outcome and is rebuilt by the next solve or by
  `repair_solver_tables()`. `rubik tables` prints the build's checksum and verification.

- Two-phase solver (S1-05, #14): a C++17 port of min2phase_rust at commit `56ce7d4` (MIT,
  D-003) in `core/src/solver_*.cpp`, behind the internal `rubik::solve` contract of TDD §7.3:
  outcomes `ok`, `invalid_state`, `budget_exhausted`, `cancelled`, `tables_unavailable`, and
  `internal_error`; target states solved as P⁻¹·A; cancel flag and monotonic deadline checked
  inside the search; every solution replayed from the start with the core's move model. Tables
  (about 0.56 MB) are built in memory on first use and shared read-only across threads.
  `rubik solve` and `rubik solve-batch`; `make solver-corpus` solves the 1,024-state D-003
  corpus with a Release build and replays every solution with the oracle (M2 Pro: p95 2.5 ms
  at 21 moves, all 1,024 verified, solutions identical to the Rust original). Licence text and
  notice in `licenses/`. No C API yet (S1-08).

- App shell (S1-09, #18): Solve and History tabs, Settings as a sheet from both headers with a
  live appearance switch (Automatic, Light, Dark) that persists, and the M0 spike screens
  under Settings › Developer in Debug builds. UI strings now come from
  `spec/strings/strings.json` (English and German) through `scripts/generate_strings.py`,
  which writes a String Catalog and typed `Strings` keys (`make strings`, checked in CI).
  New UI test target with navigation and appearance tests. The privacy manifest declares
  UserDefaults (CA92.1).

- Move notation, grammar version 1 (S1-04, #13): `rubik_parse_moves` parses
  whitespace-separated `[URFDLB](2|')?` tokens, reads typographic primes as `'`, caps input at
  200 tokens, and rejects wide, slice, and rotation tokens (and bad turns or unknown tokens)
  with the token's index, byte offset, and length. **C API 0.4.0**: `rubik_parse_moves`,
  `rubik_move`, `rubik_face`, `rubik_parse_error`, `RUBIK_STATUS_UNSUPPORTED_VERSION`.
  `spec/fixtures/notation.txt` holds the accept/reject table, checked by the core (reasons
  and positions) and the oracle (verdicts). `rubik parse TEXT`; `rubik apply` uses the full
  grammar.

- Validation steps 2–4 (S1-03, #12): `rubik_validate` now reports unknown pieces (including
  reflected corners) and duplicated pieces with their facelets, edge-flip and corner-twist
  sums, and parity, stopping at the first failing step; a valid state returns its cubies.
  **C API 0.3.0**: `rubik_cubies` and `rubik_validation.cubies` added, and
  `RUBIK_STATUS_NOT_IMPLEMENTED` is no longer returned by `rubik_validate`. The oracle
  generates `spec/fixtures/validation.txt` (35 cases covering every TDD §11 failure class);
  its valid cases were confirmed solvable with the S0-03 solver harness.

- Move model in the core (S1-02, #11): `core/src/moves.{h,cpp}` with Kociemba's six basic
  moves, cubie multiplication and inverse, `apply_move`, and `rubik apply` / `rubik
  apply-batch`. `make oracle-compare` (also in CI, on the sanitized build) checks the core
  against the oracle on 3,800 cases from 200 random states; unit tests cover the fixtures,
  identities, and invariants.

- Facelet and cubie models in the core (S1-01, #10): `core/src/cube_model.{h,cpp}` with
  Kociemba's slot tables (TDD §13), conversion from cubies to facelets, reading pieces from
  facelets (marking unknown and reflected pieces for S1-03), and `rubik cubies FACELETS`.
  The oracle reads cubie coordinates geometrically and generates
  `spec/fixtures/cubies.txt`; core tests check every fixture and round trips on 10,000
  random legal and 10,000 arbitrary states.

- Decision briefs for S0-08 (#8): current facts and a recommendation for the minimum iOS
  version (iOS 26), iPhone only for M1, English at launch, a 4+ general-audience rating
  outside the Kids category, and a free M1 with a one-time unlock considered after M1
  (D-006 to D-010). The decisions themselves are still open.
- Signing and distribution set-up (S0-09, #9, in progress): signing values in
  `ios/Config/Base.xcconfig` with an uncommitted local override, `make release-build`,
  `make archive`, and `make upload`, a privacy manifest declaring no tracking or data
  collection, `ITSAppUsesNonExemptEncryption = NO`, and `docs/apple-setup.md` with the account
  steps, including running on your own iPhone with a free Personal Team.
- Renderer spike (S0-06, #6, in progress): a RealityKit cube in non-AR mode with an
  animated turn, a seek, and a scripted 20-move playback with orbit that measures frame
  pacing against the TDD §10.1 target. The 3D geometry is tested against all oracle golden
  fixtures. The on-device measurement and the 3D-or-2D decision (D-005) are still open.
- Solver evaluation (S0-03, #3, in progress): survey of two-phase solver implementations and
  their licences, and a desktop benchmark of `min2phase_rust` (MIT) in `tools/solver-eval`
  whose every solution is verified by the oracle. Results and a recommendation to port it to
  C++ are recorded in D-003; the licence opinion and the iPhone measurement are still open.
- Design tokens (S0-07, #7): `spec/tokens/tokens.json` (token version 1) holds the TDD §3.2
  colours for light and dark themes, the sticker render palette with glyph colours, spacing,
  and radii, plus contrast rules. `scripts/generate_tokens.py` checks every rule (WCAG 2
  ratios) and generates `Tokens.swift`; CI fails if a rule breaks or the Swift is stale. A
  token preview screen renders both themes from the generated constants. Dark-theme success
  colour set to `#81C995` (9.6:1), which the TDD left open.
- Bridge spike (S0-05, #5): `rubik_validate` in the C interface (C API 0.2.0) with
  structured failures, sticker positions, and status codes in caller-owned fixed-size
  structs; a Swift wrapper that maps them to Swift types and errors; a `rubik validate`
  command; and a spike screen in the app that shows the failures. Only the first validation
  step of TDD §6 exists so far; input that passes it is reported as not yet checked, never
  as valid.
- Continuous integration (S0-02, #2) on GitHub Actions: core tests (plain and with ASan and
  UBSan) and oracle tests on Linux with GCC and Clang, and Swift package and iOS app tests on
  macOS, on every pull request and push to `main` (D-004).
- Independent move oracle (S0-04, #4): `oracle/rubik_oracle.py` models the 54 stickers as
  points in 3D space and turns faces with exact rotation matrices, independent of the cubie
  model the core will use. It reproduces the TDD §6 U-turn fixture, agrees with Kociemba's
  cubie-level move definitions for all six faces, and generates the golden fixture file
  `spec/fixtures/moves.txt` (all 18 moves plus five sequences). `make oracle`, `make fixtures`.
- Build skeleton (S0-01, #1): C++17 core library with CMake, a `rubik` command-line tool,
  a dependency-free test harness, and sanitizer builds; the public C header
  `core/include/rubik/rubik.h` at C API version 0.1.0; the `RubikCore` Swift package
  wrapping it; and an iOS app generated from `ios/project.yml` with XcodeGen. One `make`
  target per build.
- Technical design document v2.0.0 (`docs/Rubiks_Cube_Solver_TDD_v2.0.0.md`).
- Single-developer, iPhone-first implementation plan v2.1.0
  (`docs/Rubiks_Cube_Solver_Implementation_Plan.md`).
- `CLAUDE.md` with the planned architecture, cube-model invariants, and testing rules.
- Versioning policy (`docs/VERSIONING.md`), `VERSION` file, this changelog, and
  `scripts/bump_version.py` to cut releases.
- Decision log (`docs/DECISIONS.md`) with the open decisions from Implementation Plan §10 and
  their deadlines.
- Release checklist template (`docs/release-checklist.md`), copied per release to
  `docs/releases/vX.Y.Z.md`.
- `scripts/create_plan_issues.py`, which created GitHub milestones M0–M7, `kind: *` labels,
  and one issue per plan task (#1–#86). Safe to rerun; it skips what already exists.

### Changed

- Milestone versions are now `0.y.0`: M0 = 0.1.0, M1 = 0.2.0 … M7 = 0.8.0, with 1.0.0 not
  tied to a milestone (D-015). The `v0.1.0` tag on the documentation commit was removed and
  will be recreated when M0 is complete; `VERSION` is `0.0.0` until then.
- README now describes the project, its status and release plan, and links the documents.

[Unreleased]: https://github.com/cahya-wirawan/rubik-solver/commits/main
