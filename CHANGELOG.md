# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html)
as described in [docs/VERSIONING.md](docs/VERSIONING.md).

## [Unreleased]

### Added

- Decision log (`docs/DECISIONS.md`) with the open decisions from Implementation Plan §10 and
  their deadlines.
- Release checklist template (`docs/release-checklist.md`), copied per release to
  `docs/releases/vX.Y.Z.md`.
- `scripts/create_plan_issues.py`, which created GitHub milestones M0–M7, `kind: *` labels,
  and one issue per plan task (#1–#86). Safe to rerun; it skips what already exists.

### Changed

- README now describes the project, its status and release plan, and links the documents.

## [0.1.0] - 2026-12-08

### Added

- Technical design document v2.0.0 (`docs/Rubiks_Cube_Solver_TDD_v2.0.0.md`).
- Single-developer, iPhone-first implementation plan v2.1.0
  (`docs/Rubiks_Cube_Solver_Implementation_Plan.md`).
- `CLAUDE.md` with the planned architecture, cube-model invariants, and testing rules.
- Versioning policy (`docs/VERSIONING.md`), `VERSION` file, this changelog, and
  `scripts/bump_version.py` to cut releases.

[Unreleased]: https://github.com/cahya-wirawan/rubik-solver/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/cahya-wirawan/rubik-solver/releases/tag/v0.1.0
