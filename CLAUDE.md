# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

In M0 (foundations). The design documents are the source of truth; read the relevant section before building anything:

- `docs/Rubiks_Cube_Solver_TDD_v2.0.0.md` — Technical Design Document (what to build). Referenced as "TDD §N".
- `docs/Rubiks_Cube_Solver_Implementation_Plan.md` — single-developer, iPhone-first plan (order, milestones M0–M7, task IDs like `S0-03`, definition of done).

Every plan task is a GitHub issue titled `[Sx-yy] …` (#1 = S0-01 … #86 = S7-06), grouped into milestones M0–M7. Work one task at a time on its own branch. `main` is protected (ruleset "Protect main"): every change, docs included, goes through a pull request and needs the three CI checks to pass; direct pushes and force pushes to `main` are rejected. Put `Closes #N` in the PR body.

## Commands

Prerequisites: Xcode, CMake ≥ 3.20, XcodeGen (`brew install xcodegen`), Python 3. All from the repository root (`make help` lists them):

```sh
make opencv          # pinned minimal OpenCV (core, imgproc) into deps/opencv; once, then a quick check (D-017)
make core            # CMake configure + build core, run core tests (build/core)
make core-sanitize   # same with ASan + UBSan (build/core-sanitize)
make oracle          # unit tests of the independent move oracle (Python, stdlib only)
make oracle-compare  # core moves vs the oracle from 200 random states (scripts/compare_core_oracle.py)
make solver-corpus   # Release CLI (build/core-release) solves spec/fixtures/solver-corpus.txt; oracle replays every solution; p50/p95/p99 + timeouts per group. Nightly CI (nightly.yml), not per PR
make fixtures        # regenerate spec/fixtures/{moves,cubies,validation,solver-corpus,fix-corpus}.txt from the oracle
make tokens          # regenerate ios/RubikSolver/Generated/Tokens.swift from spec/tokens/tokens.json
make tokens-check    # token validation (WCAG contrast rules) + generated Swift is current
make strings         # regenerate the String Catalog + Strings.swift from spec/strings/strings.json
make strings-check   # strings: every language present, generated files current (same test run as tokens-check)
make sounds          # regenerate ios/RubikSolver/Sounds/*.wav from scripts/make_sounds.py (checked by tokens-check)
make swift-test      # swift test: compiles the core via SwiftPM and tests the Swift wrapper on macOS
make ios             # xcodegen + build the app + run its tests on an iPhone simulator
make ios-build       # xcodegen + build the app for the simulator, no tests
make release-build   # Release configuration for devices, unsigned (compile check)
make size-check      # Release device build against the 75 MB budget; make opencv-size adds all of OpenCV force-loaded
make archive         # signed Release archive; needs ios/Config/Signing.local.xcconfig
make upload          # export + upload the archive to App Store Connect
make clean
```

- Single core test case: `build/core/rubik_core_tests "<substring of case name>"`. Single Swift test: `swift test --filter <name>`.
- Oracle CLI: `python3 oracle/rubik_oracle.py apply "R U R' U'"`, `verify FACELETS "MOVES" [--target FACELETS]`. Single oracle test: `python3 -m unittest discover -s oracle -k <name>`.
- Core CLI: `build/core/rubik <command>` — each core operation gets a subcommand here before it reaches the app.
- OpenCV (D-017): `scripts/build_opencv.py` pins the commit and the CMake options (only `core` and `imgproc`, every optional dependency off, nothing downloaded) and builds `deps/opencv/host` (found by `core/CMakeLists.txt`) and `deps/opencv/OpenCV.xcframework` (binary target of `CRubikCore` in `Package.swift`). `deps/` is untracked and survives `make clean`; every target that compiles the core depends on `make opencv`. OpenCV types stay inside `core/src` (`vision.h`/`vision.cpp`); never in `rubik.h`. A new module goes in the script's `MODULES` and in `test_vision.cpp`. `licenses/opencv.txt` is generated (`python3 scripts/build_opencv.py licence`); `build_opencv.py check` fails if it or a build is stale.
- Core tests use a tiny in-repo harness (`core/tests/check.h`: `TEST_CASE`, `CHECK`, `CHECK_EQ`); any `core/tests/test_*.cpp` is picked up automatically. Warnings are errors (`-Wall -Wextra -Wpedantic -Wshadow -Wconversion -Werror`).
- `ios/RubikSolver.xcodeproj` is generated from `ios/project.yml` by XcodeGen and is not committed; edit `project.yml`, never the project. `MARKETING_VERSION` comes from `VERSION` via the generated `ios/Config/Version.xcconfig`.
- CI (`.github/workflows/ci.yml`, GitHub Actions) runs `make core`, `make core-sanitize`, `make oracle`, and the oracle comparison on Linux with GCC and Clang, and `make swift-test`, `make ios` on macOS, for every PR and push to `main` (CI retries a failed iOS test once, `TEST_RETRIES=1`; locally `make ios` does not). Code must build warning-free under GCC as well as Clang.
- Signing: `ios/Config/Base.xcconfig` holds defaults (`BUNDLE_ID_PREFIX = com.example`, empty team) and optionally includes the uncommitted `ios/Config/Signing.local.xcconfig` (template `.example`). Never put a team ID or bundle prefix in `project.yml`, since target settings would override the xcconfig. Steps for the account side: `docs/apple-setup.md`.
- `ios/RubikSolver/PrivacyInfo.xcprivacy`: add a required-reason entry in the same change that starts using such an API (UserDefaults, file timestamps, uptime clocks…). `ios/RubikSolver/Info.plist` holds only keys Xcode can't generate; everything else is `INFOPLIST_KEY_*` in `project.yml`.
- `IOS_DESTINATION=...` overrides the simulator picked by `scripts/pick_simulator.py`; `BUILD_NUMBER=...` sets `CURRENT_PROJECT_VERSION`.

## Versioning and changelog

Policy is in `docs/VERSIONING.md`. Product version lives only in `VERSION`; each milestone Mn is released as `0.(n+1).0` (M0 = 0.1.0, M1 = 0.2.0 … M7 = 0.8.0); patch bumps between milestones; 1.0.0 is not tied to a milestone. The plan's "release 1.0/2.0…" are names, not version numbers. `VERSION` is `0.0.0` until M0 is released. Any notable change adds a line under `## [Unreleased]` in `CHANGELOG.md` in the same commit. Format versions (C API, notation grammar, solver tables, session spec, tokens, persistence schema) are versioned separately and bumped in the change that alters them. Cut a release with `scripts/bump_version.py major|minor|patch|X.Y.Z` (`--dry-run` to preview); it doesn't commit or tag.

## Product in one paragraph

An offline Rubik's Cube (3×3×3) solver app, iPhone first with an optional later Android port. The user enters a cube state (face editor, move notation, later camera scan), the app validates legality, suggests guided fixes for invalid states, solves with Kociemba two-phase, verifies the solution by replay, and plays it back (2D player in M1, 3D in M2). Later milestones add practice/timer, beginner and CFOP teaching, and one smart cube over BLE.

## Architecture

```text
/core     C++17 library + command-line tools (all cube logic lives here)
  /include  Public C API headers (the only bridge surface)
  /tests    Unit tests, golden fixtures, solver corpus runner
/oracle   Independent move/replay checker — different language AND different method from core
/spec     Design tokens, strings, session spec + JSON conformance vectors (spec/session), fixtures
/ios      SwiftUI app (project.yml), Swift wrapper RubikCore (ios/RubikCore), tests
/android  Only created if/when the port happens
/docs     TDD, plan, DECISIONS.md, release checklists
```

The oracle (`oracle/rubik_oracle.py`) models stickers as 3D points rotated by integer matrices — deliberately *not* cubie tables, which is what the core uses. Never port core logic into it or vice versa. Its tests cross-check against the TDD §6 U fixture, Kociemba's cubie move tables (transcribed as test data), and the superflip. For `spec/fixtures/cubies.txt` it reads cp/co/ep/eo off the stickers geometrically (stickers sharing a 3D cubie location, slot order from the position's face names) — no facelet index tables. `spec/fixtures/moves.txt` (all 18 moves + sequences, `<moves>\t<facelets>`) and `cubies.txt` (solved, moves, sequences, 30 seeded scrambles, `<moves>\t<facelets>\t<cp>\t<co>\t<ep>\t<eo>`) are generated by the oracle, as is `fix-corpus.txt` (TDD §7.2: legal states with one seeded recolour, swap or face-grid rotation; `<kind>\t<label>\t<invalid>\t<original>\t<edit>`) and `solver-corpus.txt` (TDD §12: 1,000 uniform legal states built from random cubies via `facelets_from_cubies`, plus near, hard and target groups; `<group>\t<label>\t<facelets>\t<target>`); a test fails if any is stale — run `make fixtures`, never hand-edit. Core tests read them via `RUBIK_SPEC_DIR` (a test-only compile definition). `Package.swift` sits at the repo root (SwiftPM target paths must be inside the package) and compiles `core/src` + `core/include` as the C target `CRubikCore`; the same sources are built by `core/CMakeLists.txt`. So core sources must build under both: no generated headers or CMake-only configuration. New `core/src/*.cpp` files are picked up by both builds automatically. Internal C++ headers live in `core/src` (e.g. `cube_model.h`: `CubieCube`, `Facelets`, `to_facelets`, `read_pieces`, `to_cubies`, Kociemba's slot tables; `moves.h`: `Move`, `apply_move`, `multiply`, `inverse`, where a sequence m1 m2 is `solved * m1 * m2`; `notation.h`: `parse_moves` for grammar v1, whose accept/reject table is the hand-written spec `spec/fixtures/notation.txt`; `solver.h`: `solve(SolveRequest)` → `SolveResult{outcome, moves}`, the TDD §7.3 contract, plus `solver_testing::` hooks that only tests may call). The solver search is a port of min2phase_rust (D-003): `solver_min2phase.h`, `solver_tables.cpp`, `solver_search.cpp` carry its MIT notice and mark translated vs project code; keep that header on any file that gains translated code and list it in `licenses/README.md`. `solver.cpp` (contract, verification by replay, lazily built shared tables) is project code. `frame_analysis.h`/`.cpp`: `rubik_analyze_frame` (S3-02, TDD §7.1 step 2: read any supported frame layout upright and unmirrored into a small working image, find sticker quads, link them into a 3x3 lattice, fit a homography, sample cells in CIELAB, set quality flags; every threshold is in `FrameThresholds`, calibrated on development recordings in S3-05). Its fixtures are hand-written scenes in `spec/fixtures/frames.txt`, rendered and stored as camera frames by `core/tests/test_frame_analysis.cpp` (`RUBIK_FRAME_DEBUG=1` prints the measured values); `rubik analyze IMAGE.ppm` runs it on a picture. `fixes.h`/`fixes.cpp`: `rubik_suggest_fixes` (guided fixes, TDD §7.2) and `rubik_explain_unsolvable` (physical corrections for twist/flip/parity failures); `fix_candidates` exposes the full ranked list to tests. C API implementations of internal modules go in `core/src/api_*.cpp`; tests and the CLI include them, the apps never do.

Key cross-cutting rules (TDD §5, Plan §4):

- **All cube logic is in the C++ core**, never in Swift/Kotlin. Core operations: `validate`, `parseMoves`, `applyMove`, `suggestFixes`, `solve`, `randomState`, `analyzeFrame`, `buildState` (contracts in TDD §5.1).
- **C interface conventions** (`core/include/rubik/rubik.h`, C API version in its `RUBIK_API_VERSION_*` macros): every call returns a `rubik_status` (`int32_t`, values never renumbered) separate from its domain result; results go into caller-owned fixed-size structs (no allocation or freeing across the boundary); enum-like values are `typedef int32_t` + anonymous `enum` constants, only ever appended; `try/catch(...)` around every implementation → `RUBIK_STATUS_INTERNAL_ERROR`. The header is compiled as strict C11 (`core/tests/c_header_check.c`) — no C++ in it. The Swift side (`ios/RubikCore`) maps raw values to Swift enums with an `unrecognized(Int32)` fallback and maps statuses to thrown `RubikCoreError`s. All status mapping goes through `RubikCoreError.check`. Blocking core calls (solve, table build) run on a Dispatch queue behind `async` functions; Swift task cancellation reaches the core through a `rubik_cancel_token` handle (`ios/RubikCore/Sources/RubikCore/Solver.swift`). A domain result (illegal cube, rejected token, solve outcome) is a return value, never a thrown error.
- The Solve tab (`ios/RubikSolver/Solve/`, `SolveFlowView`) switches on `model.session.state.screen`; screens send session events and never hold flow state of their own, so restoring the session restores the screen. Move instructions (`Solve/MoveInstruction.swift`): direction in the front-facing user's terms, sentence and notation, read from the core's parsed move; `MoveInstructionTests` pins them to replay. Shared views: `CubeNetView` (2D net, glyphs, per-face VoiceOver labels), `StickerView`, `FaceLetter` (default colour scheme, glyphs, names), `CubeMath` (display states via `RubikCore`).
- `ios/RubikSolver/Renderer/`: a RealityKit `ARView` in non-AR mode (S0-06 spike, production since S2-01). `CubeModel` tracks cubies by integer grid position and rotation only (no cube logic), paints any facelet string (`paint`) and reads facelets back from 3D positions; `Cube3DView`/`CubeScene` draw the committed state, animate one `CubeTurn` towards the next, orbit, show hidden faces, and report slow frame pacing (the player then falls back to the net; setting `player.cube3d`); `RendererTests` checks that against `spec/fixtures/moves.txt` (bundled into the test target). Launch args `-preview-renderer [-renderer-autoplay]` open it directly.
- Scan recordings (S3-05): protocol, rules and format in `docs/scan-recordings.md`. Recordings live outside git (`~/RubikRecordings` or `$RUBIK_RECORDINGS`); the repo holds `spec/recordings/{heldout,development}.json` (checksums + ground truth), `spec/fixtures/recordings*` and `spec/scan/frame-thresholds.json`. Never tune anything on held-out data; `heldout.json` is written once by `scripts/scan_recordings.py lock-heldout` and pinned (`HELDOUT_MANIFEST_SHA256`). Thresholds change only via `scripts/calibrate_scan.py --write` (updates the JSON and `FrameThresholds` together). The recorder is `Scan/Recorder/` (Debug only); the `trial` set is for practice.
- `ios/RubikSolver/Scan/`: `CameraPipeline` (S3-06) owns the `AVCaptureSession` (back wide camera, 1080p 420f, late frames discarded), gates analysis to 15 fps (`AnalysisGate`), counts received/analysed/dropped frames and buffers in flight (`CameraStats`), and reports `FrameAnalysis` results on the main actor; capture lock and torch go through it. `CameraSoakView` (Debug only, Settings › Developer, or `-camera-soak MINUTES`) is the ten-minute leak soak; it passes with no out-of-buffer drops, nothing in flight after stop and < 20 MB memory growth. The camera usage string is `INFOPLIST_KEY_NSCameraUsageDescription` in `project.yml`.
- `rubik_validate` runs TDD §6 steps 1–4 in order and stops after the first step with a failure; `failure_count == 0` means legal and solvable, with `cubies` filled. Its cases live in `spec/fixtures/validation.txt` (oracle-generated: sticker edits on solved, plus a scrambled copy of each).
- **Expose the core through a narrow C interface**, even though Swift can import C++ directly — Android's JNI layer must reuse the same header. Fixed-width enums, explicit lengths/strides, handles with documented lifetimes; exceptions are translated inside the boundary; async work owns its inputs.
- **Session controller** (Swift, later Kotlin) owns draft state, revision IDs, request cancellation, playback, lifecycle. Its behaviour is specified as JSON conformance vectors in `/spec` (initial state + events → expected state + effects) so a port is a translation. Results are tagged with input revision + request ID; stale results are ignored. One active solve per session. Spec: `spec/session/session-spec.json` (bump `version` when behaviour changes) and `spec/session/vectors.json` (hand-written; never generate them from the implementation). Swift: `ios/RubikSession` (SwiftPM target `RubikSession`): `SessionController.reduce(state, event)` is pure and returns the spec's transition ID; `SessionRunner` (`@MainActor @Observable`) executes effects via `RubikCore` and a `SessionStore` (persistence lands in S1-11). Every new transition needs a spec entry and a vector, or `everySpecTransitionIsCoveredByAVector` fails. Persistence: `ios/RubikPersistence` (SwiftPM target `RubikPersistence`), Core Data with the model built in code in `Schema.swift`. To change the schema, add a new version there (never edit an old one), bump `PersistenceSchema.current`, and add a migration test from the previous version; migration is explicit (`SolveStore.migrateIfNeeded`, inferred mapping per step) because Core Data can't find code-built models on its own. `AppModel` (app target) owns the store and the `SessionRunner`, restores the stored state on launch (then sends `restored`) and stores it when the app leaves the foreground; launch with `-in-memory-store` for clean UI tests. Debug launch arguments for UI tests: `-ui-test-draft FACELETS` opens review with that cube; `-solver-fault OUTCOME [-solver-delay-ms N]` swaps in a `FixedOutcomeSolver` (the runner takes any `CubeSolver`). `-ui-test-store NAME [-ui-test-reset-store]` uses an on-disk store in the temporary directory that survives relaunches (restart tests). `-ui-test-store-fail` makes the store fail to open. `ScreenStatesUITests` captures every screen state in both themes (`docs/screens.md`; `make store-screenshots`). Primary buttons use `.prominentButton()` (accent/onAccent), never `.borderedProminent`. `Solve/MismatchView.swift` is the TDD §8 recovery (`mismatch` re-enters from the expected state, spec v6). Review failure text maps from the core result in `Solve/FailureMessage.swift` (TDD §2.4); guided fixes and the unsolvable-cube assistant are in `Solve/GuidedFixView.swift` (`FixWording` names stickers and pieces; applying a fix sends `edit`, which review accepts since spec v5).
- **Design tokens and strings** come from single source files in `/spec` that generate platform constants. UI strings come from `spec/strings/strings.json` (English + German, D-008; every key needs every language and a translator comment): edit it, run `make strings`, commit it with the generated `ios/RubikSolver/Generated/{Localizable.xcstrings,Strings.swift}`, and use `Strings.*` (`LocalizedStringResource`) in views — never string literals. Strings with `%@`/`%lld` become functions (`Strings.playerProgress(3, 20)`); English must use plain sequential specifiers, translations may use positional ones (`%2$lld`). Debug-only developer screens are the exception. Tokens: edit `spec/tokens/tokens.json` (bump its `version` on renames/removals), run `make tokens`, commit both it and the generated `Tokens.swift`; never hand-edit the Swift or hard-code colours/radii in views — use `Tokens.Colors.*`, `Tokens.Sticker`, `Tokens.Spacing.unit * n`, `Tokens.Radius.*`. The token file's `contrast` rules are enforced by the generator; if one fails, fix the colour, don't loosen the rule. Launch the app with `-preview-tokens` to open the token preview screen. The app shell (`ios/RubikSolver/Shell/`) has the Solve and History tabs (TDD §2.1) and Settings as a sheet from both headers; the appearance choice is applied via the windows' `overrideUserInterfaceStyle` (SwiftUI's `preferredColorScheme` does not revert to the system setting live). The M0 spike screens are reachable from Settings › Developer in Debug builds only. UI tests live in `ios/RubikSolverUITests`; don't pass `-<defaultsKey>` launch arguments to test a setting, since the argument domain overrides the app's own writes.
- Build each core operation as a desktop CLI first, then bridge, then screen, then tests (vertical slices).

## Cube model invariants (TDD §6) — get these exactly right

- **Facelet string:** 54 ASCII symbols, face order `URFDLB`, nine per face, row-major from top-left viewed from outside. Image orientation per face is fixed by the table in TDD §6.
- **Cubies:** `cp[8] co[8] ep[12] eo[12]`. Corner positions `URF UFL ULB UBR DFR DLF DBL DRB`; edge positions `UR UF UL UB DR DF DL DB FR FL BL BR`.
- **Golden fixture:** U on solved → `UUUUUUUUU BBBRRRRRR RRRFFFFFF DDDDDDDDD FFFLLLLLL LLLBBBBBB`.
- **Moves:** stored as face + clockwise quarter-turn count; emitted as `R`, `R2`, `R'`; HTM metric.
- **Notation grammar v1:** tokens `[URFDLB](2|')?`, whitespace-separated, typographic primes normalized to `'`, max 200 tokens; wide/slice/rotation moves rejected with a reason naming the token.
- **Validation order:** (1) alphabet, centers, 9 per color → (2) each piece exactly once, no reflected corners → (3) edge flip sum even, corner twist sum ≡ 0 mod 3 → (4) corner/edge permutation parity equal. Each failure class is a distinct UI error.
- **Default color scheme** (flows with no physical cube): U white, F green, R red, B blue, L orange, D yellow.
- **Target-state solving:** solve `P⁻¹·A`; pin the composition order with a fixture.
- **Solver outcomes:** `ok`, `invalid_state`, `budget_exhausted`, `cancelled`, `tables_unavailable`, `internal_error`. Length limit 21 HTM with a 22-move fallback for the last quarter of the budget (D-016); playback must allow 22 moves. Every solution is replayed from the immutable original state and must match exactly, or playback is suppressed.

## Testing philosophy

This is a solo project, so tests stand in for reviewers (Plan §1, §4.1). Never weaken or skip:

- the independent move oracle and golden fixtures (write the fixture *before* the code for anything in the cube model),
- replay verification of every solution,
- sanitizers on core tests.

CI plan: core tests with sanitizers + oracle comparison on every push (Linux OK), iOS build with unit/UI tests on every push, nightly full solver corpus with timings. `main` always builds and passes; unfinished features are compiled out, not hidden.

## Constraints to respect

- **Licensing:** no GPL-only solver code in the shipped binary. Kociemba's Python solver is a spec/fixture source only. min2phase (dual GPLv3/MIT) is a candidate — verify the licence at the pinned commit. Decision goes in `docs/DECISIONS.md` (task S0-03).
- **Solver tables** carry format version, generator ID, bounds, and checksum; are verified before init; a corrupt/missing table yields a recoverable error, never a crash or network download. D-011: they are generated in memory on first use and checked by `core/src/solver_table_check.cpp` against a pinned checksum; if you change table code, bump `kTableFormatVersion`/`kTableGenerator` and re-pin from a build that passes `make solver-corpus` (`build/core/rubik tables` prints it).
- **Offline is the product:** nothing in solve/learn/practice flows may wait on a network.
- **Never guess silently:** never auto-recolor or rotate grids to force a legal state; every state change is an explicit user action that creates a new revision.
- **Colour is never the only channel:** stickers/chips also carry a glyph, name, or text.
- Record decisions in `docs/DECISIONS.md` (entry template and index of open decisions inside; never delete an entry, supersede it).
- Each release gets a filled-in copy of `docs/release-checklist.md` at `docs/releases/vX.Y.Z.md`.
