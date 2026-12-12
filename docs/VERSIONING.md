# Versioning

## Product version

The product version is a [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html)
number `MAJOR.MINOR.PATCH`, stored in one place: the `VERSION` file at the repository root.
Everything else (the iOS marketing version, later the Android `versionName`, release tags)
is derived from it.

The app has no public API, so the version follows the release plan (Implementation Plan §3)
and not API compatibility. Every milestone is a `0.y.0` release, with the minor number one
higher than the milestone number:

| Version | Milestone | Plan's release name |
| --- | --- | --- |
| `0.1.0` | M0 Foundations | – (not shipped to the store) |
| `0.2.0` | M1 "Solve" | Release 1.0 |
| `0.3.0` | M2 "3D and guided fixes" | Release 1.1 |
| `0.4.0` | M3 "Scan" | Release 2.0 |
| `0.5.0` | M4 "Practice" | Release 2.5 |
| `0.6.0` | M5 "Learn" | Release 3.0 |
| `0.7.0` | M6 "CFOP" | Release 3.5 |
| `0.8.0` | M7 "Smart cube" | Release 4.0 |
| `1.0.0` | Not tied to a milestone | Declared when you consider the app stable and feature-complete |

The plan and the TDD still use their own release names ("release 1.0", "release 2.0"). Those
are names, not version numbers: the table above is the mapping.

M4 to M7 can be reordered at the gate after M3 (Implementation Plan §3). If they are, the
milestone that ships next takes the next number in the table; the numbers stay in order.

`VERSION` holds the last released version, `0.0.0` until M0 is released. Work on a milestone
stays under `Unreleased` in the changelog until the milestone is released.

Between milestone releases, while the version is `0.y.z`:

- **PATCH** for every release between milestones: bug fixes, copy fixes, performance work,
  and small user-visible additions that do not justify a milestone.
- **MINOR** only for the next milestone release.
- **MAJOR** stays 0 until 1.0.0 is declared. The rules for MAJOR after 1.0.0 are decided then
  and recorded in [DECISIONS.md](DECISIONS.md).

Pre-release identifiers such as `-beta.1` are **not** used in `VERSION`: App Store Connect
only accepts numeric `X.Y.Z` marketing versions. Betas are distinguished by build number.

## Build numbers

- **iOS:** `CFBundleShortVersionString` = `VERSION`. `CFBundleVersion` is a monotonically
  increasing integer, never reset between versions. `make archive` defaults it to the number
  of commits on the current branch (`git rev-list --count HEAD`); archive from `main` so it
  only grows.
  Other `make` targets use `BUILD_NUMBER` (default 1); a plain Xcode build gets 1 from
  `ios/Config/Base.xcconfig`. Settings shows both as "VERSION (build)".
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
scripts/bump_version.py minor          # or: patch | major | X.Y.Z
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
