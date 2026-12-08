# Versioning

## Product version

The product version is a [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html)
number `MAJOR.MINOR.PATCH`, stored in one place: the `VERSION` file at the repository root.
Everything else (the iOS marketing version, later the Android `versionName`, release tags)
is derived from it.

The app has no public API, so the major and minor numbers follow the release plan
(Implementation Plan §3) and not API compatibility:

| Version range | Meaning |
| --- | --- |
| `0.y.z` | Pre-release development: M0 foundations and M1 work before the first store release. Minor bumps for milestones or notable slices, patch bumps for fixes |
| `1.0.0` | M1 "Solve" |
| `1.1.0` | M2 "3D and guided fixes" |
| `2.0.0` | M3 "Scan" |
| `2.5.0` | M4 "Practice" |
| `3.0.0` | M5 "Learn" |
| `3.5.0` | M6 "CFOP" |
| `4.0.0` | M7 "Smart cube" |

M4 to M7 can be reordered at the gate after M3 (Implementation Plan §3). If they are, the
milestone that ships next takes the next number in the table; the numbers stay in order.

Between planned releases:

- **PATCH** for bug fixes, copy fixes, and performance work with no new user-visible feature.
- **MINOR** for a smaller user-visible addition that does not justify a milestone release.
- **MAJOR** only for the planned releases above, or for a change that drops support for
  existing data or devices (for example raising the minimum iOS version, or a persistence
  migration that cannot carry old records forward).

Pre-release identifiers such as `-beta.1` are **not** used in `VERSION`: App Store Connect
only accepts numeric `X.Y.Z` marketing versions. Betas are distinguished by build number.

## Build numbers

- **iOS:** `CFBundleShortVersionString` = `VERSION`. `CFBundleVersion` is a monotonically
  increasing integer set by CI (the CI build number), never reset between versions.
- **Android (if ported):** `versionName` = `VERSION`, `versionCode` monotonically increasing.

## Internal format and interface versions

These are versioned independently of the product, because they protect compatibility
between code, data, and the two platforms. Each one is bumped in the same change that
alters it, and the change is noted in the changelog.

| Item | Scheme | Bump when |
| --- | --- | --- |
| Core C API (`core/include`) | SemVer, exposed as version constants in the public header | Major: any breaking change to a signature, enum value, struct layout, or ownership rule. Minor: additions. Patch: behaviour fixes |
| Notation grammar (TDD §6) | Integer, currently `1` | Any change to accepted or rejected tokens |
| Solver table format (TDD §7.3) | Integer plus generator ID and checksum in the table header | Any change to layout, coordinates, or generator |
| Session specification and vectors (TDD §5.2) | Integer in the spec file | Any change to states, events, transitions, or effects |
| Design tokens (`spec/`) | Integer in the token file | Renamed or removed tokens |
| Persistence schema (TDD §9) | Integer per store, with a tested migration | Any schema change |

## Changelog

`CHANGELOG.md` follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/).

- Every change that a user, a tester, or a future port would care about adds a line under
  `## [Unreleased]` in the same commit, under one of: `Added`, `Changed`, `Deprecated`,
  `Removed`, `Fixed`, `Security`.
- Write entries for people, not for git: what changed and why it matters, with the task
  ID (for example `S1-05`) where one applies.
- Internal format bumps from the table above go under `Changed` and name the new version.

## Cutting a release

```sh
scripts/bump_version.py 1.0.0          # or: major | minor | patch
scripts/bump_version.py patch --dry-run # preview only
```

The script requires a clean working tree and a non-empty `Unreleased` section. It writes
the new version to `VERSION`, turns `Unreleased` into a dated release section, opens a new
empty `Unreleased`, and updates the comparison links. Then:

```sh
git commit -am "Release vX.Y.Z"
git tag -a vX.Y.Z -m "vX.Y.Z"
git push origin main vX.Y.Z
```

Tag the commit that is uploaded to App Store Connect for the store release. Git tags are
always `v` + `VERSION`.
