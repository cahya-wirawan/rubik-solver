# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

Pre-implementation. The repository currently holds only the design documents; there is no code, build system, or test suite yet. Treat these as the source of truth and read the relevant section before building anything:

- `docs/Rubiks_Cube_Solver_TDD_v2.0.0.md` — Technical Design Document (what to build). Referenced as "TDD §N".
- `docs/Rubiks_Cube_Solver_Implementation_Plan.md` — single-developer, iPhone-first plan (order, milestones M0–M7, task IDs like `S0-03`, definition of done).

When build/test commands come into existence (M0 task S0-01: "core and app build from a clean checkout with one command each"), add them to this file.

## Versioning and changelog

Policy is in `docs/VERSIONING.md`. Product version lives only in `VERSION`; each milestone Mn is released as `0.(n+1).0` (M0 = 0.1.0, M1 = 0.2.0 … M7 = 0.8.0); patch bumps between milestones; 1.0.0 is not tied to a milestone. The plan's "release 1.0/2.0…" are names, not version numbers. `VERSION` is `0.0.0` until M0 is released. Any notable change adds a line under `## [Unreleased]` in `CHANGELOG.md` in the same commit. Format versions (C API, notation grammar, solver tables, session spec, tokens, persistence schema) are versioned separately and bumped in the change that alters them. Cut a release with `scripts/bump_version.py major|minor|patch|X.Y.Z` (`--dry-run` to preview); it doesn't commit or tag.

## Product in one paragraph

An offline Rubik's Cube (3×3×3) solver app, iPhone first with an optional later Android port. The user enters a cube state (face editor, move notation, later camera scan), the app validates legality, suggests guided fixes for invalid states, solves with Kociemba two-phase, verifies the solution by replay, and plays it back (2D player in M1, 3D in M2). Later milestones add practice/timer, beginner and CFOP teaching, and one smart cube over BLE.

## Planned architecture

```text
/core     C++17 library + command-line tools (all cube logic lives here)
  /include  Public C API headers (the only bridge surface)
  /tests    Unit tests, golden fixtures, solver corpus runner
/oracle   Independent move/replay checker — different language AND different method from core
/spec     Design tokens, strings, session-controller JSON test vectors, fixtures
/ios      SwiftUI app, Swift package wrapping the core, tests
/android  Only created if/when the port happens
/docs     TDD, plan, DECISIONS.md, release checklists
```

Key cross-cutting rules (TDD §5, Plan §4):

- **All cube logic is in the C++ core**, never in Swift/Kotlin. Core operations: `validate`, `parseMoves`, `applyMove`, `suggestFixes`, `solve`, `randomState`, `analyzeFrame`, `buildState` (contracts in TDD §5.1).
- **Expose the core through a narrow C interface**, even though Swift can import C++ directly — Android's JNI layer must reuse the same header. Fixed-width enums, explicit lengths/strides, handles with documented lifetimes; exceptions are translated inside the boundary; async work owns its inputs.
- **Session controller** (Swift, later Kotlin) owns draft state, revision IDs, request cancellation, playback, lifecycle. Its behaviour is specified as JSON conformance vectors in `/spec` (initial state + events → expected state + effects) so a port is a translation. Results are tagged with input revision + request ID; stale results are ignored. One active solve per session.
- **Design tokens and strings** come from single source files in `/spec` that generate platform constants. UI strings must come from the string file.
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
- **Solver outcomes:** `ok`, `invalid_state`, `budget_exhausted`, `cancelled`, `tables_unavailable`, `internal_error`. Every solution is replayed from the immutable original state and must match exactly, or playback is suppressed.

## Testing philosophy

This is a solo project, so tests stand in for reviewers (Plan §1, §4.1). Never weaken or skip:

- the independent move oracle and golden fixtures (write the fixture *before* the code for anything in the cube model),
- replay verification of every solution,
- sanitizers on core tests.

CI plan: core tests with sanitizers + oracle comparison on every push (Linux OK), iOS build with unit/UI tests on every push, nightly full solver corpus with timings. `main` always builds and passes; unfinished features are compiled out, not hidden.

## Constraints to respect

- **Licensing:** no GPL-only solver code in the shipped binary. Kociemba's Python solver is a spec/fixture source only. min2phase (dual GPLv3/MIT) is a candidate — verify the licence at the pinned commit. Decision goes in `docs/DECISIONS.md` (task S0-03).
- **Solver tables** carry format version, generator ID, bounds, and checksum; are verified before init; a corrupt/missing table yields a recoverable error, never a crash or network download.
- **Offline is the product:** nothing in solve/learn/practice flows may wait on a network.
- **Never guess silently:** never auto-recolor or rotate grids to force a legal state; every state change is an explicit user action that creates a new revision.
- **Colour is never the only channel:** stickers/chips also carry a glyph, name, or text.
- Record decisions in `docs/DECISIONS.md` (entry template and index of open decisions inside; never delete an entry, supersede it).
- Each release gets a filled-in copy of `docs/release-checklist.md` at `docs/releases/vX.Y.Z.md`.
