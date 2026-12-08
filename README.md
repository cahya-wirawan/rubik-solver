# rubik-solver

[![CI](https://github.com/cahya-wirawan/rubik-solver/actions/workflows/ci.yml/badge.svg)](https://github.com/cahya-wirawan/rubik-solver/actions/workflows/ci.yml)

An offline Rubik's Cube solver for iPhone, with an optional Android port later.

You enter your cube's state with a face editor, move notation, or (later) the camera. The app
checks that the state is reachable, suggests fixes for misread stickers, finds a short solution
with Kociemba's two-phase algorithm, verifies it by replay, and walks you through it move by
move. No account, no network.

## Status

**Milestone M0 (foundations).** The build skeleton exists; no cube logic yet. Progress is
tracked as GitHub issues, one per plan task, grouped into milestones M0 to M7.

| Version | Milestone | Adds |
| --- | --- | --- |
| 0.1.0 | M0 Foundations | Build skeleton, move checker, solver choice, renderer spike (not shipped) |
| 0.2.0 | M1 "Solve" | Manual and notation entry, validation, solver, 2D player, history |
| 0.3.0 | M2 "3D and guided fixes" | 3D player, guided fixes, hands-free playback, export |
| 0.4.0 | M3 "Scan" | Camera scanning |
| 0.5.0 | M4 "Practice" | Scrambles, timer, statistics, patterns, sharing |
| 0.6.0 | M5 "Learn" | Beginner method with hints |
| 0.7.0 | M6 "CFOP" | CFOP method and algorithm trainer |
| 0.8.0 | M7 "Smart cube" | One smart-cube model over Bluetooth |

Each release from M1 on is a valid stopping point. 1.0.0 is not tied to a milestone; it is
declared when the app is considered stable. Dates and estimates are in the implementation plan.

## Building

Needs Xcode, CMake 3.20 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`), and Python 3.

```sh
make core         # build the C++ core and run its tests
make swift-test   # build the Swift wrapper around the core and run its tests
make ios          # generate the Xcode project, build the app, test it on a simulator
make help         # all targets
```

## Documents

| Document | What it is |
| --- | --- |
| [Technical design](docs/Rubiks_Cube_Solver_TDD_v2.0.0.md) | What to build: product, design system, architecture, cube model, components, targets |
| [Implementation plan](docs/Rubiks_Cube_Solver_Implementation_Plan.md) | How one developer builds it: milestones, tasks, estimates, risks |
| [Decisions](docs/DECISIONS.md) | Decision log, with the open decisions and their deadlines |
| [Release checklist](docs/release-checklist.md) | Template copied for each release |
| [Apple setup](docs/apple-setup.md) | Signing, App Store Connect, and TestFlight steps |
| [Versioning](docs/VERSIONING.md) | Version numbering, changelog rules, how to cut a release |
| [Changelog](CHANGELOG.md) | Notable changes per version |

## Architecture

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
