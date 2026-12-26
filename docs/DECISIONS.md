# Decisions

The single decision log for the project (Implementation Plan §1, §4.1). Write a decision here
in the week it is made. Never delete an entry: if a decision is reversed, mark it
`Superseded by D-NNN` and add a new entry.

Each entry records what was decided, why, and what evidence it rests on, so that a later
you (or a later port) can tell whether the reasons still hold.

## Index

| ID | Decision | Status | Decide by | Task |
| --- | --- | --- | --- | --- |
| [D-001](#d-001-iphone-first) | First platform | Decided | – | – |
| [D-002](#d-002-versioning-scheme) | Versioning scheme | Superseded by D-015 | – | – |
| [D-003](#d-003-solver-adapt-or-write) | Solver: adapt an implementation or write one | Decided; A13 check before M1 submission | – | S0-03 |
| [D-004](#d-004-ci-service) | CI service | Decided | M0, during S0-02 | S0-02 |
| [D-005](#d-005-3d-renderer-or-2d-only) | 3D renderer or 2D player only | Decided; A13 check at start of M2 | Confirmed at start of M2 | S0-06 |
| [D-006](#d-006-minimum-ios-version) | Minimum iOS version | Decided | – | S0-08 |
| [D-007](#d-007-iphone-only-or-ipad-too) | iPhone only or iPad too | Decided | – | S0-08 |
| [D-008](#d-008-launch-language) | Launch language | Decided | – | S0-08 |
| [D-009](#d-009-declared-audience-and-age-rating) | Declared audience and age rating | Decided | – | S0-08 |
| [D-010](#d-010-monetization) | Monetization | Decided | – | S0-08 |
| [D-011](#d-011-solver-tables-bundled-or-generated) | Solver tables bundled or generated on first launch | Decided | – | S1-06 |
| [D-012](#d-012-android-port) | Android port: now, later, or never | Open | Gates after M1, M2, M3 | Plan §7 |
| [D-013](#d-013-order-of-m4-to-m7) | Order of M4 to M7 | Open | Gate after M3 | Plan §3 |
| [D-014](#d-014-smart-cube-model) | Which smart cube | Open | Before M7 | Plan §6 M7 |
| [D-015](#d-015-milestone-versions-are-0y0) | Milestone versions are 0.y.0 | Decided | – | – |
| [D-016](#d-016-solver-falls-back-to-22-moves) | Solver falls back to 22 moves | Decided | – | S1-07 follow-up |
| [D-017](#d-017-opencv-version-modules-and-build) | OpenCV version, modules, and build | Decided | – | S3-01 |
| [D-018](#d-018-colour-classification-method-and-limits) | Colour classification method and limits | Decided | – | S3-03 |
| [D-019](#d-019-auto-capture-stability) | Auto-capture stability | Decided | – | S3-08 |
| [D-020](#d-020-the-player-never-switches-from-3d-to-the-net-by-itself) | The player never switches from 3D to the net by itself | Decided | – | – |
| [D-021](#d-021-scan-checks-the-centre-colour-against-the-default-scheme) | Scan checks the centre colour against the default scheme | Decided | – | – |

## Entry template

```markdown
## D-NNN Title

- **Status:** Open | Decided | Superseded by D-NNN
- **Decide by:** date or gate, and task ID
- **Decided on:** YYYY-MM-DD

**Context.** What forces the decision, with TDD and plan references.

**Options.** The real candidates.

**Decision.** What was chosen.

**Evidence.** Measurements, devices, links, commits.

**Consequences.** What this rules in and out, and what to revisit if it changes.
```

---

## D-001 iPhone first

- **Status:** Decided
- **Decided on:** 2026-12-08

**Context.** One developer, 40 hours a week. Building both platforms in parallel roughly
doubles the application work (Implementation Plan §1, §7).

**Decision.** Build and ship the iPhone app first. Android is a port with its own cost, decided
at the gates in D-012, not assumed.

**Consequences.** Keep all cube logic in the C++ core behind the C interface, and keep the
session controller's behaviour in JSON vectors, so a later port is a translation and not a
redesign. Android-only TDD items (16 KB pages, target API level, edge-to-edge) are deferred
until the port.

## D-002 Versioning scheme

- **Status:** Superseded by D-015
- **Decided on:** 2026-12-08

**Decision.** Semantic Versioning with `VERSION` as the single source, release numbers tied to
the plan's milestones (M1 = 1.0.0 … M7 = 4.0.0), `0.y.z` before the first store release, no
pre-release suffixes, and separate version numbers for internal formats. Details in
[VERSIONING.md](VERSIONING.md).

**Consequences.** Every notable change adds a line to `CHANGELOG.md` in the same commit.
Releases are cut with `scripts/bump_version.py` and tagged `vX.Y.Z`.

## D-003 Solver: adapt or write

- **Status:** Decided
- **Decide by:** 12 February 2027 (end of M0), task S0-03
- **Decided on:** 2026-12-10

**Context.** TDD §7.3, §12. The solver must be legally usable in a closed-source store binary,
fast enough on the oldest supported iPhone, and small enough for the 75 MB app budget
(TDD §10.1).

**Options.**

1. Adapt a permissively licensed two-phase implementation. min2phase states dual GPLv3 and
   MIT in its README; the licence must be confirmed at the commit you would pin.
2. Write a clean implementation from Kociemba's published description. Plan §8 and §9 put
   this at about 10 extra days in S1-05.

GPL-only implementations are excluded unless a licence opinion approves them. Kociemba's
Python solver is a specification and fixture source only.

**Evidence to collect.** For each candidate: licence text at the pinned commit (and a licence
opinion if one can be obtained), 100 states solved on the oldest iPhone and verified by
replay, warm and cold latency, table size, start-up time, and move-length distribution.

**Candidates surveyed (2026-12-08).** GitHub search for two-phase solvers in C, C++, Rust,
and Swift, plus the implementations named in TDD §13.

| Candidate | Language | Licence at the commit read | Usable in a closed-source app |
| --- | --- | --- | --- |
| `cs0x7f/min2phase_rust` @ `56ce7d4f65b0d2cc49496c43a7ddfff094b227c1` | Rust, one file (1,518 lines), no dependencies beyond `lazy_static` and `rand` | MIT, in a `LICENSE` file and `Cargo.toml`. Copyright (c) 2024 Chen Shuang | Yes, with the notice on the licence screen |
| `cs0x7f/min2phase` @ `4d183b9eff81` | Java | "License GPLv3" and "License MIT" sections in the README; no `LICENSE` file | Probably under the MIT option, but less clear than the Rust port by the same author |
| `efrantar/rob-twophase` | C++ | GPL-3.0 | No |
| `hkociemba/RubiksCube-TwophaseSolver` | Python | GPL-3.0 | No; specification and fixture source only |
| `muodov/kociemba` | Python and C | GPL-2.0 | No |

No other credible permissive implementation was found; the rest are small, unlicensed, or
GPL.

**Desktop measurement of min2phase_rust (2026-12-08).** Apple M2 Pro, release build, using
`tools/solver-eval`. Corpus: solved, the 18 single moves, the oracle's five fixture sequences
(including the superflip), and 1,000 seeded 100-move scrambles. Every solution was replayed
by the independent oracle: 2,048 of 2,048 reached the solved state.

| Measure | 21-move limit | 20-move limit |
| --- | --- | --- |
| Table build (first call) | 47 ms | same |
| Peak memory added by tables | about 0.6 MB | same |
| Solve time, 1,000 random states, p50 / p95 / p99 / max | 0.34 / 2.2 / 3.5 / 12.6 ms | 0.62 / 16 / 46 / 230 ms |
| Solution length, random states, mean / max | 20.6 / 21 HTM | 19.8 / 20 HTM |
| Superflip | 0.47 s | 4.5 s |

Against TDD §10.1 (warm p95 ≤ 250 ms and cold p95 ≤ 2 s on baseline devices, 22 HTM at p95
as a stretch): the 21-move numbers leave a margin of about 100× on warm p95 and 40× on table
build, before accounting for a slower phone. Hard positions are the risk: a strict length
limit can take seconds. The solver should therefore take the first verified result under a
loose limit and spend the remaining budget improving it, which is what TDD §7.3 already
specifies.

**Recommendation.** Port `min2phase_rust` to C++17 inside `core/` under its MIT licence, in
S1-05, keeping the copyright notice for the licence screen. Reasons: it is the only candidate
with an unambiguous permissive licence; it meets the targets with a wide margin on desktop;
it builds its tables in memory in under 50 ms, so there is no table asset to package,
checksum, or repair (which also answers most of D-011); and a C++ port keeps one language in
the core, so SwiftPM and a later Android NDK build need nothing new. Linking the Rust crate
directly was rejected: it would add a Rust toolchain and prebuilt binaries to every app
build. Writing a solver from Kociemba's description stays the fallback, at about 10 extra
days.

**First device run (2026-12-10, not the oldest iPhone).** iPhone 14 Pro (A16), iOS 27.2.1,
Release build, same corpus and harness as the desktop run, built for iOS with
`tools/solver-eval/ios/run.sh`. All 2,048 solutions replayed to the solved state with the
oracle.

| Measure | 21-move limit | 20-move limit |
| --- | --- | --- |
| Table build (first call) | 26 ms | same |
| Peak memory added by tables | about 2 MB (`ru_maxrss`, coarse on iOS) | same |
| Solve time, 1,000 random states, p50 / p95 / p99 / max | 0.36 / 2.5 / 4.1 / 14.5 ms | 0.64 / 16.7 / 47 / 234 ms |
| Solution length, random states, mean / max | 20.6 / 21 HTM | 19.8 / 20 HTM |
| Superflip | 0.48 s | 4.6 s |

The phone is within about 15% of the M2 Pro on every measure. It is above the oldest
supported device (D-006: A13), so item 2 below stays open; repeat the run there.

**Still needed before this is decided.**

1. ~~A licence opinion that MIT permits use in a closed-source store app, or a decision to
   rely on the MIT text without one (Plan §8).~~ Settled 2026-12-10: rely on the MIT text
   (see "Licence" below).
2. ~~100 states solved on the oldest iPhone and verified by replay.~~ Waived 2026-12-10: no
   A13 iPhone is available. The iPhone 14 Pro run stands in (see "Decision" below); the A13
   check moves to S1-05 and S1-24.
3. A note in the port of which parts are translated from min2phase_rust and which are
   project code, so the licence screen and any later audit can tell them apart.

**Licence (decided 2026-12-10).** Rely on the MIT text without a legal opinion. Checked at the
pinned commit `56ce7d4f`: a plain MIT `LICENSE` file ("Copyright (c) 2024 Chen Shuang") and
`license = "MIT"` in `Cargo.toml`, with no other licence or notice in the repository. Chen
Shuang, the author of min2phase, wrote 11 of the 13 commits; the Java original is also
offered under MIT by the same author. The other two are a 6-line fix to `src/lib.rs` and a
test from one contributor (Sergey Kacheev, August 2025), submitted after the repository was
already MIT. The Rust crate's dependencies (`rand`, `lazy_static`) are not used by a C++
port. Obligations: keep the copyright notice and the full MIT text in every ported source
file's header and on the app's licence screen. Pin the commit the port is made from; if it
differs from `56ce7d4f`, read its licence and new authors again before porting.

**Decision.** Port `min2phase_rust` to C++17 inside `core/` under its MIT licence, in S1-05,
as recommended. Decided on the iPhone 14 Pro (A16) run instead of the oldest supported
iPhone (A13), because none is available. The margin makes this safe: warm p95 is 2.5 ms
against a 250 ms target and table build 26 ms against a 2 s cold budget, so even an A13
several times slower stays far inside both.

**Consequences.** No table asset to ship (D-011 can follow). Item 3 above becomes part of
S1-05. The A13 measurement is not dropped: run `tools/solver-eval/ios/run.sh` (or the ported
solver) on an A13 iPhone before the M1 submission, at the latest in the S1-24 device pass;
if p95 there exceeds 250 ms at the 21-move limit, revisit this decision.

## D-004 CI service

- **Status:** Decided
- **Decide by:** M0, task S0-02
- **Decided on:** 2026-12-08

**Context.** Plan §4.3 needs three jobs: core tests with sanitizers and oracle comparison on
every push (can run on Linux), the iOS build with unit and UI tests on every push, and a
nightly full solver corpus with timings.

**Options.** Xcode Cloud, or a hosted service with macOS runners such as GitHub Actions.

**Decision.** GitHub Actions (`.github/workflows/ci.yml`). The repository is public, so
standard Linux and macOS runners are free; the cost concern with macOS minutes on a private
repository no longer applies. Jobs: core and oracle on Linux with GCC and Clang, including
the sanitizer build, and the Swift package plus iOS app tests on macOS. All run on every pull
request and every push to `main`.

**Consequences.** The nightly solver-corpus job is added with the corpus in S1-07. Xcode Cloud
stays an option for TestFlight uploads once the Apple Developer membership exists (S0-09). If
the repository becomes private again, revisit the macOS job's trigger to save minutes.

## D-005 3D renderer or 2D only

- **Status:** Decided, to be confirmed on the oldest iPhone at the start of M2
- **Decide by:** 12 February 2027 (S0-06), confirmed at the start of M2
- **Decided on:** 2026-12-10

**Context.** TDD §3.3, §12, Plan §4.4, §9. The renderer spike measures one animated turn and
one seek with RealityKit in non-AR mode on the oldest iPhone. `RealityView` needs iOS 18;
iOS 16 and 17 need `ARView` in non-AR mode, so this interacts with D-006.

**Options.** 3D player in M2 as planned (S2-01), or keep the 2D net player as the only player
and drop S2-01.

**Evidence to collect.** Frame pacing against the TDD §10.1 target (≥95% of frames within
budget at 60 Hz) on the oldest iPhone.

**Spike built (2026-12-08, S0-06).** `ios/RubikSolver/Renderer/`: 26 rounded cubies with token
sticker colours in an `ARView` in non-AR mode (available on iOS 16 and later, so the spike
does not presuppose D-006), a key and a fill light, and the three-quarter camera of TDD §3.3.
A turn reparents one layer under a pivot, animates it (280 ms quarter, 400 ms half, ease in
and out), then snaps the cubies back onto the grid. A seek resets and applies moves
instantly. Its geometry is checked against the oracle: after each of the 23 golden fixtures,
the stickers read back from their 3D positions match exactly.

On the iOS 26.5 simulator (M2 Pro), the scripted 20-move playback with orbit gave 415 frames,
99.3% within 16.7 ms, p95 16.8 ms, 3 dropped. Simulator numbers say nothing about a phone.

**To measure on the oldest iPhone.** Install a Release or Debug build (needs signing, S0-09),
open "Renderer spike" from the home screen, tap "Play 20 + orbit", and read the result line,
which is also logged as `[RendererSpike]` in the device console. Run it three times after a
cold launch and record device, iOS version, and thermal state. Then tap "Seek to 10" and
record the seek time. Decide: 3D in M2 if at least 95% of frames are within budget, otherwise
stay on the 2D player.

**First device run (2026-12-09, not the oldest iPhone).** iPhone 14 Pro (A16), iOS 27.2.1,
Release build signed with a Personal Team, three cold launches with
`-preview-renderer -renderer-autoplay`, results read from the `[RendererSpike]` log:

| Run | Frames | Within 16.7 ms | p50 | p95 | Max | Dropped |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 407 | 99.3% | 16.7 ms | 16.9 ms | 118.2 ms | 8 |
| 2 | 410 | 99.0% | 16.7 ms | 16.9 ms | 50.1 ms | 6 |
| 3 | 412 | 99.0% | 16.7 ms | 16.9 ms | 37.4 ms | 4 |

The final state matched in every run. RealityKit rendered at 60 Hz, not the panel's 120 Hz,
so 16.7 ms is the right budget. Run 1's 118 ms frame is likely first-launch setup. Seek time
and thermal state were not recorded. This is above the oldest supported device (D-006: iPhone
SE 2nd generation or iPhone 11, A13), so it does not decide D-005; repeat the same three runs
there.

**Decision.** 3D player in M2 as planned (S2-01), decided on the iPhone 14 Pro runs (99.0 to
99.3% of frames within budget) because no A13 iPhone is available. The seek time was not
measured; a seek is a reset plus at most 20 instant moves on 26 entities, so it is not
expected to matter, but record it with the A13 runs.

**Consequences.** The 2D net player is still built in M1 and stays the fallback (S2-01
includes automatic fallback to the net). The A13 check moves to the start of M2: S2-01 is done
only when the TDD §10.1 frame-pacing target is met on the oldest iPhone, so run the spike's
"Play 20 + orbit" three times and "Seek to 10" there before starting S2-01. If fewer than 95%
of frames are within budget, supersede this decision and drop S2-01.

## D-006 Minimum iOS version

- **Status:** Decided
- **Decide by:** 12 February 2027, task S0-08, after the renderer spike
- **Decided on:** 2026-12-09

**Context.** The TDD proposes iOS 16. Each older version is another device to test alone. A
higher floor opens newer APIs (for example `RealityView` on iOS 18). Apps must be built with
the SDK Apple currently requires, but the deployment target can be lower (TDD §5.3).

**Evidence to collect.** Current install-base data, the APIs each floor rules out, and which
test devices you own.

**Facts (gathered 2026-12-08).**

- Install base: TelemetryDeck (November 2026, iPhone and iPad) shows iOS 27 at 60.7%, iOS 26
  at 32.2%, iOS 18 at 5.4%, older versions under 2%. Apple's own figures (February 2026) had
  iOS 18 at 24% of iPhones, so the iOS 18 share is falling fast. M1 ships around August 2027,
  shortly before iOS 28.
- Devices: iOS 16 runs on iPhone 8 and later; iOS 17 and 18 on iPhone XS/XR and later; iOS 26
  and iOS 27 on iPhone 11 and later plus iPhone SE (2nd and 3rd generation). So a floor of
  iOS 18 keeps only the iPhone XS, XS Max, and XR beyond what iOS 26 covers.
- APIs: `RealityView` needs iOS 18 (the S0-06 spike uses `ARView`, which works on all of
  them); Observation (`@Observable`) needs iOS 17; iOS 26 introduced the current system design
  language, so a lower floor means checking every screen in two visual styles.

**Recommendation: iOS 26.** It covers about 93% of devices today and more by August 2027,
needs one visual style, and makes the oldest test device an iPhone SE (2nd generation) or
iPhone 11 (A13), which are cheap second-hand and also cover the small-screen layout. The cost
is excluding iPhone XS/XR owners and people who have not updated, about 5% today. If reach
matters more than testing effort, iOS 18 is the fallback: it adds the XS/XR (A12) as the
oldest test device and a second visual style to check. Lower than iOS 18 is not worth it.

**Decision.** iOS 26 is the minimum. The deployment target is 26.0 in `ios/project.yml` and
`Package.swift`. It does not wait for the renderer spike: the spike uses `ARView`, which works
on every candidate floor, so D-005 is independent of it.

**Consequences.** One visual style to design and test, so the TDD §3.1 note about testing
both appearances on iOS 16 to 18 no longer applies. The oldest test device is an iPhone
SE (2nd generation) or iPhone 11 (A13); the on-device runs for S0-03 and S0-06 use it.
`RealityView` and Observation are available. iPhone XS/XR owners are excluded; revisit if
TestFlight or support requests show demand from them.

## D-007 iPhone only or iPad too

- **Status:** Decided
- **Decide by:** 12 February 2027, task S0-08
- **Decided on:** 2026-12-09

**Context.** iPad adds the two-pane layout in S2-09 and another device to test. TDD §3.5.

**Recommendation: iPhone only for M1, revisit at the gate after M1.** iPhone-only apps still
run on iPads in compatibility mode, so iPad owners are not locked out. Declaring iPad support
adds iPad screenshots to every submission and a second layout to test, and the two-pane
layout is already scheduled for S2-09 (M2). The project is already set to iPhone only
(`TARGETED_DEVICE_FAMILY = 1` in `ios/project.yml`).

**Decision.** iPhone only for M1, as recommended. Revisit at the gate after M1, before S2-09.

**Consequences.** Submissions need iPhone screenshots only. iPads run the app in
compatibility mode; nothing needs to break there, but it is not tested beyond a smoke run.

## D-008 Launch language

- **Status:** Decided
- **Decide by:** 12 February 2027, task S0-08
- **Decided on:** 2026-12-09

**Context.** TDD §4. Every string comes from the string file regardless, so more languages
can follow later. The choice affects store listing work and lesson content in M5 and M6.

**Recommendation: English only at launch, localisation-ready from the first screen.** Each
extra language adds translation and review of every string, the store listing and
screenshots, and later the lesson content in M5 and M6, all of which one person must check.
Keep every string in a String Catalog from S1 on and run a pseudo-locale (TDD §11) so a later
language is translation work only. Add a language when there is evidence of demand, for
example from TestFlight testers or App Store Connect sales by territory.

**Decision.** English and German at launch. English is the primary (development and App
Store Connect) language; German is a full localisation, not a later addition.

**Consequences.** Every UI string, accessibility label, and error message ships in both
languages from M1 on, so the string file gets a German column from the first screen and a
missing German string fails the build or tests, the same way a missing English one does.
German text runs about 30% longer, so the pseudo-locale and layout tests must use German as
well as the pseudo-locale, especially on the small-screen iPhone SE. The App Store listing,
keywords, and screenshots are made twice for each submission. Lesson content in M5 (beginner)
and M6 (CFOP) must be written and reviewed in German too; budget for that when those
milestones are planned. Notation stays `URFDLB` in both languages.

## D-009 Declared audience and age rating

- **Status:** Decided
- **Decide by:** 12 February 2027, task S0-08
- **Decided on:** 2026-12-09

**Context.** TDD §5.3, §12. A puzzle app attracts children. The declared audience constrains
analytics, advertising, and any later online features, and must be set before store
submission.

**Facts (gathered 2026-12-08).** App Store age ratings are now 4+, 9+, 13+, 16+, and 18+
(12+ and 17+ were removed). Since 31 January 2026 every app must answer Apple's updated
age-rating questionnaire before it can be submitted. The Kids category is a separate,
opt-in choice with extra rules: no third-party analytics or advertising, and a parental gate
before links out of the app or purchases.

**Recommendation: rated 4+, general audience, not in the Kids category.** The app has no
objectionable content, no user-generated content, and no online features, so the
questionnaire should give 4+, and anyone can download it. Staying out of the Kids category
keeps later options (a paid unlock, optional online features) free of parental-gate
requirements. The offline releases already collect no data and use no third-party analytics
(TDD §9), which matches what a young audience needs anyway; keep it that way unless this
decision is revisited.

**Decision.** Rated 4+, general audience, not in the Kids category.

**Consequences.** Answer the age-rating questionnaire for 4+ (`docs/apple-setup.md` §2). No
third-party analytics, advertising, or data collection, which matches the privacy manifest.
Any later online feature, user-generated content, or external link must be checked against
this rating before it is built.

## D-010 Monetization

- **Status:** Decided
- **Decide by:** before S1-26 (App Store submission of M1)
- **Decided on:** 2026-12-09

**Context.** TDD §12. Undecided. Proposed constraint: no model may gate offline solving of the
user's own cube or interrupt playback.

**Options.** Free; paid up front; free with a one-time in-app purchase that unlocks later
features (for example Learn, CFOP, or the smart cube); subscription; advertising.

**Recommendation: release M1 free with no purchases, and decide on a one-time unlock at the
gate after M1.** M1 is the solve flow, which the constraint above says must stay free anyway.
Adding purchases in M1 would add StoreKit code, restore-purchase handling, the Paid Apps
agreement with banking and tax forms, and more App Review surface, for a feature set that
would be free regardless. A one-time unlock for later milestones fits an offline app and the
constraint; a subscription is hard to justify without ongoing online costs; advertising
conflicts with the offline, uninterrupted experience and with a young audience (D-009). If
you want income from M1, paid up front is the simplest model, at the cost of fewer downloads
and testers.

**Decision.** M1 ships free with no in-app purchases. Whether later milestones get a
one-time unlock is decided at the gate after M1. Solving the user's own cube offline and
uninterrupted playback are never gated, whatever is chosen then.

**Consequences.** No StoreKit code and no Paid Apps agreement (banking, tax) are needed for
M1; the Free Apps agreement is enough. Keep features of later milestones separable so a
one-time unlock remains possible. Advertising and subscriptions are ruled out unless this
decision is superseded.

## D-011 Solver tables bundled or generated on first launch

- **Status:** Decided
- **Decide by:** during S1-06
- **Decided on:** 2026-12-10

**Context.** TDD §7.3, §10.1. Bundling costs app size; generating costs first-launch time and
must meet the 2 s cold-solve target. Either way the tables carry a format version, generator
ID, bounds, and checksum, and a corrupt or missing table must give the recoverable
`tables_unavailable` error.

**Evidence to collect.** Shipped size compressed and memory-mapped, extraction cost, on-device
generation time on the oldest iPhone, and cold-start memory.

**Note (2026-12-08).** If D-003 adopts the min2phase port, its tables are built in memory in
47 ms on desktop and take about 0.6 MB, so generating them at first use is the natural
answer and there is no table asset to bundle, checksum, or repair. Confirm the build time on
the oldest iPhone; a build-time checksum test of the generated tables would still catch a
porting error.

**Decision.** Generate the tables in memory on first use; ship no table asset. Every build is
verified before use (`core/src/solver_table_check.{h,cpp}`): table format version 1,
generator `min2phase_rust@56ce7d4f/cpp-port-1`, coordinate bounds, and an FNV-1a 64 checksum
over every value (`0x9fd3402ffb1c4e8c`), computed element by element so it does not depend
on padding, endianness, or compiler. A build that fails is discarded and reported as
`tables_unavailable`; it is not cached, so the next solve, or `repair_solver_tables()` behind
the "Repair now" action of TDD §2.4, builds again.

**Evidence.** The C++ port's tables: about 0.56 MB, built in 17 ms (M2 Pro, Release); the
Rust original built them in 26 ms on an iPhone 14 Pro (D-003). The checksum is pinned from a
build whose 1,024 corpus solutions the oracle verified, and CI checks it on Linux x86-64 with
GCC and Clang; local builds check it on Apple silicon.

**Consequences.** No asset to package, extract, or memory-map, so TDD §5.3's page-size
concern for memory-mapped assets does not arise for the solver. Changing the table code or
layout means bumping the format version and generator, and re-pinning the checksum from a
build that passes `make solver-corpus` (`rubik tables` prints it). Confirm the build time on
an A13 iPhone with the S1-24 device pass (D-003).

## D-012 Android port

- **Status:** Open
- **Decide by:** the gates after M1 (Aug 2027), M2 (Nov 2027), and M3 (Feb 2028)

**Context.** Plan §7. Porting everything adds about 159 focused days.

**Options.**

1. Never. The only choice that finishes the whole roadmap by December 2028.
2. After M2: about 78 days, Android reaches M2 parity around the end of March 2028, and every later
   milestone costs its iPhone days plus its add-on.
3. After M3: about 103 days, porting once after the riskiest feature has proved itself.

**Note.** A personal Play developer account created after 13 November 2023 needs a closed test
with at least 12 testers for 14 days before production access. Recruit 15 or more.

## D-013 Order of M4 to M7

- **Status:** Open
- **Decide by:** the gate after M3

**Context.** Plan §3. M4 to M7 are independent and can be reordered freely. M7 is the most
dispensable. Version numbers stay in order whichever ships next (see
[VERSIONING.md](VERSIONING.md)).

## D-014 Smart cube model

- **Status:** Open
- **Decide by:** before M7

**Context.** TDD §7.6, §12, Plan M7. Support one exact model that you own. Do not start until
you have the cube and have confirmed you can read its protocol and recover from disconnects.

**Evidence to collect.** Hardware in hand, protocol documentation or sample code, the firmware
versions you can test, and the behaviour on disconnect and reconnect.

## D-015 Milestone versions are 0.y.0

- **Status:** Decided
- **Decided on:** 2026-12-08
- **Supersedes:** D-002 (the milestone-to-version mapping only; the rest of D-002 stands)

**Context.** D-002 tied store releases to the plan's release names (M1 = 1.0.0 … M7 = 4.0.0).
That makes a first, deliberately small release look like a finished 1.0, and it gave M0 no
version of its own.

**Decision.** Each milestone Mn is released as `0.(n+1).0`: M0 = 0.1.0, M1 = 0.2.0, M2 = 0.3.0,
… M7 = 0.8.0. Releases between milestones are patch bumps. 1.0.0 is not tied to a milestone
and is declared when the app is considered stable. `VERSION` holds the last released version
and is `0.0.0` until M0 is released. The plan's release names ("release 1.0") remain names.

**Consequences.** The tag `v0.1.0`, created on the documentation commit, was deleted and will
be recreated on the commit that completes M0; its changelog entries moved back to
Unreleased. Store builds carry 0.x marketing versions. Details in
[VERSIONING.md](VERSIONING.md).

## D-016 Solver falls back to 22 moves

- **Status:** Decided
- **Decided on:** 2026-12-10

**Context.** TDD §7.3, §12: solve within a 2 s budget; at least 99.9% of the corpus solved in
time; 22 HTM at p95 is a stretch target, so a 22-move solution is acceptable. The S1-07 hard
set showed one position (every corner twisted, every edge flipped) that needs about 2.5 s to
find a solution of at most 21 moves (M2 Pro, Release), but only 20 ms at 22. With a hard
21-move limit, the user would get "budget exhausted" for a legal cube.

**Options.** (1) Keep 21 and accept timeouts on such positions. (2) Search at 22 from the
start: shorter waits, but many more 22-move solutions. (3) Search at 21 first and fall back to
22 for the rest of the budget.

**Decision.** Option 3. `SolveRequest::fallback_length` (C `fallback_length`, added in C API
0.6.0; Swift `fallbackLength`, default 22): the 21-move search gets the first 3/4 of the
budget, and if it finds nothing the 22-move search gets the rest, up to the same deadline.
Every solution is still verified by replay.

**Evidence.** Corpus run (M2 Pro, Release, 2 s budget): 1,114 of 1,114 states solved. Only
the one hard position used the fallback: 22 moves in 1.5 s. The uniform states are unchanged
(p95 2.3 ms, at most 21 moves).

**Consequences.** Playback must allow 22 moves. A state needing more than 1.5 s at 21 HTM
gets 22 moves. The nightly corpus runs with the app's setting (`--fallback-length 22`) and
reports how many solutions used the fallback. Revisit on the A13 device pass (D-003): a
slower phone uses the fallback more often.

## D-017 OpenCV version, modules, and build

- **Status:** Decided
- **Decided on:** 2026-12-11

**Context.** The scanner (M3, TDD §8) runs its image processing in the C++ core with OpenCV.
TDD §10 and §11: the app must stay within 75 MB per device, OpenCV is built with only the
modules the scanner uses, and every dependency is pinned with its redistribution terms checked.
CLAUDE.md: core sources build under both CMake and SwiftPM, without CMake-only configuration.

**Options.** Version: OpenCV 4.14.0 (July 2026, the latest 4.x) or 5.1.0 (November 2026).
Build: the official prebuilt iOS framework (every module, no simulator arm64 slice to pin
against our options), a binary committed to the repository, or a build from a pinned commit
by a script, cached in CI.

**Decision.** OpenCV 4.14.0, commit `0654a42e19215ef25b1d367d822f3c630447e7c7`, modules
`core` and `imgproc` only, built from source by `scripts/build_opencv.py` (`make opencv`)
into the untracked `deps/opencv`. These are static libraries with every optional dependency
off: no image codecs, video I/O, IPP, KleidiCV, Carotene, OpenCL, LAPACK, TBB or OpenMP, the
system zlib, and nothing downloaded at configure time (the script fails if anything is). There
are two outputs:
- `deps/opencv/host`: the CMake package that `core/CMakeLists.txt` finds.
- `deps/opencv/OpenCV.xcframework`: macOS, iOS and iOS simulator, arm64 only. `Package.swift`
  uses it as a binary target of `CRubikCore`.

A stamp file holds the pin and the options; the script rebuilds only when they change. CI
caches the output keyed on the script's hash (and the Xcode version on macOS).

5.x was not chosen because it moves the contour and polygon functions into a new `geometry`
module that `imgproc` depends on, and its API is still settling. The 4.x series is still
released. Moving to 5.x later changes the script and the S3-02 code, nothing else.

**Evidence.** Release build for iPhone, measured with `scripts/size_check.py` (zip of the app
bundle, standing in for the store's compressed download):
- App today: 3.6 MB on disk, 0.9 MB compressed. Nothing calls OpenCV yet, so dead stripping
  removes all of it.
- Upper bound (`make opencv-size`): every OpenCV object force-loaded and dead stripping off.
  9.8 MB on disk, 3.3 MB compressed.

The iOS static library is 9.5 MB. One build of all three Apple slices takes about 1 min 40 s
on an M2 Pro; the host build takes about 50 s. Licences that ship: OpenCV (Apache 2.0, with
its COPYRIGHT notice) and Berkeley SoftFloat (BSD-3, inside `core`), in `licenses/opencv.txt`,
which the script generates from the pinned source (`build_opencv.py licence`).

**Consequences.**
- OpenCV stays inside `core/src` (`vision.h` exposes no OpenCV types), so the C API and an
  Android port are unaffected. Android needs its own slice of the same build (and 16 KB
  alignment, TDD §5.3) when D-012 says so.
- A module S3-02 needs beyond `core` and `imgproc` is added to `MODULES` in the script, and
  the module test in `core/tests/test_vision.cpp` is updated with it.
- A fresh checkout needs `make opencv` once, about 3 minutes with the source fetch, before
  Xcode or `swift build` can build the package; every make target that compiles the core
  depends on it.
- Intel Macs and x86_64 simulators are not supported by the Apple slices.

## D-018 Colour classification method and limits

- **Status:** Decided
- **Decide by:** S3-03 (#48)
- **Decided on:** 2026-12-26

**Context.** TDD §7.1 step 4: use the six centre samples as palette anchors, compare each
sticker with them in CIELAB with calibrated distances and confidence margins, and leave poor
or ambiguous readings unresolved instead of guessing. The target (TDD §10.1, Plan S3-03) is
at least 95% exact first-pass states, measured on the development recordings (S3-05).

**Options.**
- Distance: CIE76 (Euclidean Lab), CIEDE2000, or LCh with chosen weights for lightness,
  chroma and hue.
- Assignment: nearest centre per sticker, or a balanced assignment forcing nine per colour.

**Decision.** Nearest centre per sticker in CIEDE2000 (kL = kC = kH = 1). Confidence is
1 − nearest / runner-up distance. A sticker is unresolved below confidence 0.2 or above
distance 25. Each face's frames are combined per cell by the median first. No balanced
assignment: counts may flag a suspect reading in review (S3-04), but never change one (TDD
§7.1 step 5). Code: `core/src/color_classification.h`. Measured with `scripts/evaluate_scan.py`.

**Evidence.** On the 22 development sessions (4 cubes, 3 lightings, normal bursts; each face
combines its frames without a quality flag, or with a grid when none is clean):
- CIE76: 21 of 22 exact. One saturated red glitter sticker (cube A) was read as orange: it is
  nearer red in hue and lightness but nearer orange in chroma.
- CIEDE2000: 22 of 22 exact, no wrong or unresolved sticker. The smallest margin is
  runner-up / nearest = 1.33.
- LCh with chroma down-weighted: also 22 of 22, with margins up to 1.54. Rejected because the
  weights would be fitted to these sessions; CIEDE2000 is the standard and fits nothing.
- Single frames (frame k of every face) with CIEDE2000: 118 of 119 exact, no wrong sticker,
  one unresolved. Over 6,232 single-frame stickers there was no wrong reading. No correct one
  falls below confidence 0.2 (the first are at 0.25), and correct distances reach 17.2. So the
  limits sit just under and well above what correct readings show. There are no errors to
  place them against yet.
- Condition bursts are not scored. The glare burst of 20261225-150850-1507 was recorded with
  the cube a quarter turn off, so its ground truth does not apply.

The core test classifies `spec/fixtures/classification.txt` (written by `evaluate_scan.py
--write-fixture` from development data only) and requires every session exact. CIEDE2000 is
checked against the 34 published pairs of Sharma, Wu and Dalal (2005) in
`spec/fixtures/ciede2000.txt`.

**Consequences.**
- The held-out set has not been used; its first evaluation tells whether the limits hold.
- Errors in later recordings or the scan study (S3-10) are what to place the limits
  against. Change them here and in `ClassifierLimits` together.
- Illumination differences between faces are handled only by the anchors coming from the
  same session and by CIEDE2000's weighting. Dim frames read against normal-light anchors do
  fail (the dim and clipped condition bursts). The scan prompts for light (`low_light`)
  before capture, so such frames are not captured.

**Update 2026-12-26 (live overlay).** The scan preview read stickers against the centres
captured so far, so an orange sticker on B (third face; red known, orange not) showed as red.
Owner feedback from the first device tests: red and orange are confused in the live overlay.
`classify_tentative` now counts a centre not yet captured as a possible runner-up at
`centre_gap` (10.7, the smallest gap between different centres above) minus the distance to
the nearest known centre. On the 22 development sessions in capture order the overlay went
from 641 right / 355 unknown / 60 wrong to 585 right / 471 unknown / 0 wrong (stickers only,
centres excluded). The final reading (`classify`, all six centres) is unchanged.

## D-019 Auto-capture stability

- **Status:** Decided
- **Decide by:** S3-08 (#53)
- **Decided on:** 2026-12-26

**Context.** TDD §7.1 step 3: when geometry and samples are stable for a calibrated number of
frames, lock exposure, white balance and focus and capture automatically; offer a manual
shutter and a setting to turn auto-capture off. TDD §11 asks for the stability and
auto-capture thresholds to be calibrated on development fixtures.

**Options.**
- What counts as steady: corner movement between consecutive analysed frames, cell colour
  change, or both.
- How long: a number of steady frames, or a time.

**Decision.**
- **Steady pair:** two consecutive frames are steady when both found a grid, no corner moved
  by more than 0.05 of the grid's side, and no cell's colour changed by more than 2
  (CIEDE2000). This is `frames_stable` / `rubik_frames_stable`, with limits in
  `StabilityLimits`.
- **Capture:** auto-capture takes a face after 5 usable frames in a row, each steady with the
  one before: about a third of a second at 15 analysed frames per second. Those five frames
  are what the capture keeps (`ScanModel.framesPerCapture`).
- **New face only:** it captures only when the live centre matches no captured face
  (`rubik_face_preview.same_centre_as`), so after a capture it waits for the user to turn
  the cube.
- **Locking:** the first capture locks exposure, white balance and focus for the rest of the
  scan, so all six faces are read under the same camera settings.
- **Settings:** auto-capture is on by default, with a switch in Settings; the shutter works
  either way.

**Evidence.** `python3 scripts/evaluate_scan.py --stability` on the 22 development sessions
(consecutive frames of each burst, about 15 per second):

| Condition | Pairs | Corner shift p50 / p95 / max | Colour change p95 / max | Steady |
|---|---|---|---|---|
| normal (held still) | 643 | 0.015 / 0.039 / 0.149 | 0.28 / 0.61 | 97.2% |
| motion (phone moving) | 4 | 0.105 / 0.246 / 0.246 | 1.05 / 1.05 | 25.0% |
| far | 5 | 0.067 / 0.200 / 0.200 | 5.00 / 5.00 | 20.0% |

- 112 of 132 normal bursts reach 5 steady usable frames in a row within their 6 frames. A
  live hold lasts longer than a recording burst.
- Most motion frames have no grid at all (blur), so only 4 pairs have one to compare.
- Colour change hardly separates the conditions. Its limit is loose; it is there to notice a
  different face, or a change in light, at the same place.

**Consequences.**
- The held-out set has not been used. The scan study (S3-10) measures time to capture and
  wrong captures on real use; change the limits here and in `StabilityLimits` together.
- A face captured from a moving phone is still possible with the manual shutter. Its frames
  are the steady run at that moment, at least one frame.

## D-020 The player never switches from 3D to the net by itself

- **Status:** Decided
- **Decided on:** 2026-12-26

**Context.** TDD §3.3 says to fall back to the 2D net player "if the 3D renderer fails to
initialize or frame pacing stays below target on a device". The player measured frame pacing
during turns and, if it missed the TDD §10.1 target, switched to the net in the middle of a
solve and turned the 3D setting off. On an iPhone 14 Pro the switch happened while the cube
looked smooth: first because of a wrong budget on 120 Hz screens (#155), then once more after
that fix. Owner feedback: the switch is confusing and must never happen.

**Decision.**
- The player stays in the view the user chose. No switch during a solve on frame pacing, and
  the 3D setting is only changed by the user.
- The net is still used when 3D is off in Settings, and when the device can't run the
  renderer at all (`Cube3DView.isSupported`), decided before the player opens.
- Frame pacing is still measured in the renderer spike (Settings › Developer) and by
  `FramePacingReport`, as a check for TDD §10.1, not as a switch.

**Consequences.**
- Supersedes the frame-pacing part of TDD §3.3's fallback; the initialization part stays.
- A device that is really too slow shows a slow 3D cube; the user can turn 3D off in
  Settings.

## D-021 Scan checks the centre colour against the default scheme

- **Status:** Decided
- **Decided on:** 2026-12-26

**Context.** The scan coaches the default scheme (white on top, green in front, then turn to
the left) and already waits when a captured face is shown again (D-019). A *different* wrong
face, such as orange shown for red after turning the cube the wrong way, was only found in
review as an impossible cube. Owner question after the first device tests: should the scan
refuse a face whose centre has the wrong colour? TDD §1 lets the user's centres define the
palette, so cubes with other schemes must still scan.

**Options.**
- Refuse the face: breaks cubes with other colours.
- No check: wrong faces are found only in review.
- A soft gate: auto-capture waits and says why; the shutter keeps the face anyway.

**Decision.**
- **Soft gate.** While the live centre clearly has another face's default colour,
  auto-capture waits and the prompt names both colours. The shutter keeps the face; that
  turns the check off for the rest of the scan (the cube may have other colours).
- **How colours are told** (`check_centre`, `CentreLimits`; `rubik_check_centre`,
  `rubik check-centre`): white by chroma below 18; from 24 a colour by hue: red/orange from
  -30° to 68°, yellow 74°–124°, green 128°–215°, blue 225°–325°. Between bands, or chroma 18–24:
  unsure, which never blocks.
- **Red and orange** are 4° apart at the closest on the recordings (red 31°–41°, orange
  45°–60°), too close to tell alone. Either is accepted for R or L until the other is
  captured; then orange must have the larger hue (it did by at least 9° in every session, a
  margin of 3° is unsure). Red shown for L after orange was taken for R gets its own prompt:
  red and orange look swapped, the cube was probably turned the wrong way.

**Evidence.** Centres of the 22 development sessions (4 cubes, 3 lights) in capture order: the
right face is OK 132 of 132 times, never unsure. Any other not yet captured face shown instead
is caught 308 of 330 times; the 22 misses are orange for red (or red for orange) before the
other is captured, which the swap prompt then catches at L.

**Consequences.**
- Cubes with another scheme need one shutter tap per scan; the coach already names the
  default colours.
- The held-out set has not been used. The scan study (S3-10) shows whether the bands hold in
  more light; change `CentreLimits` and this entry together.
