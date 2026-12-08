# rubik-solver

An offline Rubik's Cube solver for iPhone, with an optional Android port later.

You enter your cube's state with a face editor, move notation, or (later) the camera. The app
checks that the state is reachable, suggests fixes for misread stickers, finds a short solution
with Kociemba's two-phase algorithm, verifies it by replay, and walks you through it move by
move. No account, no network.

## Status

**Design stage.** There is no code yet. Development is planned to start on 4 January 2027
with milestone M0 (foundations).

| Release | Milestone | Adds |
| --- | --- | --- |
| 1.0 "Solve" | M1 | Manual and notation entry, validation, solver, 2D player, history |
| 1.1 "3D and guided fixes" | M2 | 3D player, guided fixes, hands-free playback, export |
| 2.0 "Scan" | M3 | Camera scanning |
| 2.5 "Practice" | M4 | Scrambles, timer, statistics, patterns, sharing |
| 3.0 "Learn" | M5 | Beginner method with hints |
| 3.5 "CFOP" | M6 | CFOP method and algorithm trainer |
| 4.0 "Smart cube" | M7 | One smart-cube model over Bluetooth |

Each release is a valid stopping point. Dates and estimates are in the implementation plan.

## Documents

| Document | What it is |
| --- | --- |
| [Technical design](docs/Rubiks_Cube_Solver_TDD_v2.0.0.md) | What to build: product, design system, architecture, cube model, components, targets |
| [Implementation plan](docs/Rubiks_Cube_Solver_Implementation_Plan.md) | How one developer builds it: milestones, tasks, estimates, risks |
| [Decisions](docs/DECISIONS.md) | Decision log, with the open decisions and their deadlines |
| [Release checklist](docs/release-checklist.md) | Template copied for each release |
| [Versioning](docs/VERSIONING.md) | Version numbering, changelog rules, how to cut a release |
| [Changelog](CHANGELOG.md) | Notable changes per version |

## Planned architecture

- **`core/`** — a C++17 library with all cube logic: the cube model, notation parser,
  validation, guided fixes, solver, replay verification, and later scanning and teaching. It
  is exposed through a narrow C interface so that iOS and a possible Android port share it.
- **`oracle/`** — an independent move and replay checker, written differently from the core,
  used to verify it.
- **`spec/`** — design tokens, UI strings, session-controller test vectors, and fixtures
  shared across platforms.
- **`ios/`** — the SwiftUI app, wrapping the core in a Swift package.

## Version

The current version is in [`VERSION`](VERSION). See [VERSIONING.md](docs/VERSIONING.md).
