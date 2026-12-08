# Implementation Plan (Single Developer, iPhone First)
## Rubik’s Cube Solver for iOS and Android

**Document reference** Google ADK-IMPL-RUBIK-001  
**Implements** Technical Design Document Google ADK-TDD-RUBIK-001, version 2.0.0  
**Status** Draft  
**Version** 2.1.0. Version 2.0.0 was the single-developer plan with three availability scenarios. Version 1.0.0 was the nine-person plan  
**Date** 8 December 2026  
**Basis** One developer, 40 hours a week, iPhone first, assumed start Monday 4 January 2027

Section references such as “TDD §7.2” point to the design document. This plan says in what order one person should build it, how long each piece is estimated to take, and what must be true before each release ships.

## 1. What changes with one person

The design in the TDD stays the same. The order, the scope of each release, and the process change.

1. **iPhone first.** Everything is built and shipped as an iPhone app. Android is a port with its own cost (§7), decided at a gate, not assumed.
2. **Smaller, more frequent releases.** The TDD’s release 1 is split in two, and its release 3 in three, so that something ships every few months and each release can be the last one if you choose to stop.
3. **Work is sequential.** The team plan ran core work ahead of client work in parallel. Alone, each milestone is built as a vertical slice: core, then bridge, then screen, then tests.
4. **Tests replace reviewers.** With no second engineer, correctness rests on the independent move oracle, golden fixtures, sanitizers, and replay verification. These are kept in full.
5. **Process is cut to what one person needs.** No cross-team conformance suite, no gate meetings, no decision-record folder. One decisions file, one checklist per release.
6. **Some things cannot be done alone.** Testers, usability participants, and a licence opinion have to come from other people. §8 lists them and when to line them up.

The full TDD scope on iPhone is estimated at 364 focused days, which at 40 hours a week runs to December 2028. With the Android port it is about 523 days. That is a multi-year project for one person, so the plan is built around stopping points.

## 2. Planning assumptions

| Assumption | Value used |
| --- | --- |
| Focused day | About six hours of concentrated work. Estimates are in focused days |
| Availability | 40 hours a week. About 27 of those are counted as focused development, which is 4.5 focused days. The rest goes to builds, store administration, tester coordination, reading, and planning |
| Start | Monday 4 January 2027. This date is my assumption. If you start on another date, shift every date below by the same amount |
| Contingency | 20% is added when converting days to calendar weeks, and each milestone is rounded up to whole weeks |
| Pace | Conventional development pace. No speed-up from AI coding tools is assumed, and no learning time for technologies new to you is included |
| Skills | You are comfortable in C++ and in Swift with SwiftUI. 3D rendering, computer vision, and Bluetooth are treated as normal tasks, which is optimistic if they are new to you |
| Platform | iPhone, with the stack the TDD names: Swift and SwiftUI, RealityKit in non-AR mode, AVFoundation, Core Bluetooth, Core Data |
| Equipment | A Mac that runs the Xcode version Apple currently requires for App Store uploads, an Apple Developer Program membership, and at least one iPhone running the oldest iOS version you decide to support |
| Design input | The four mocked-up screens and the token set from the TDD are the starting designs |

**Calibrate early.** At the end of M0, divide the days you actually spent by the 19 estimated. Multiply every later estimate by that factor. This one number corrects for your pace, your tools, and your learning curve better than any assumption above.

## 3. Roadmap

Days are focused days for the iPhone app. Weeks are counted from the start and include the contingency. The target date is the Friday that ends the milestone, and for M1 to M7 it is the date the release is submitted or live.

| Milestone | Ships | Days | Weeks | Starts | Target date |
| --- | --- | --- | --- | --- | --- |
| M0 Foundations | Nothing. Proves the solver, the bridge, and the renderer | 19 | 1–6 | 4 Jan 2027 | 12 Feb 2027 |
| M1 Release 1.0 “Solve” | Manual and notation entry, validation, solver, 2D player, history | 98 | 7–33 | 15 Feb 2027 | 20 Aug 2027 |
| M2 Release 1.1 “3D and guided fixes” | 3D player, guided fixes, hands-free playback, export | 38 | 34–44 | 23 Aug 2027 | 5 Nov 2027 |
| M3 Release 2.0 “Scan” | Camera scan | 59 | 45–60 | 8 Nov 2027 | 25 Feb 2028 |
| M4 Release 2.5 “Practice” | Scrambles, timer, statistics, patterns, sharing | 33 | 61–69 | 28 Feb 2028 | 28 Apr 2028 |
| M5 Release 3.0 “Learn” | Beginner method with hints | 43 | 70–81 | 1 May 2028 | 21 Jul 2028 |
| M6 Release 3.5 “CFOP” | CFOP method and algorithm trainer | 39 | 82–92 | 24 Jul 2028 | 6 Oct 2028 |
| M7 Release 4.0 “Smart cube” | One smart-cube model | 35 | 93–102 | 9 Oct 2028 | 15 Dec 2028 |
| **Total, iPhone** | | **364** | | | |

The dates contain no allowance for holidays beyond the 20% contingency. A two-week break moves everything after it by two weeks.

M1 and M2 together are the TDD’s release 1. M4, M5, and M6 together are its release 3.

**Stopping points.** After M1 you have a complete, useful, offline app. After M2 it matches the mocked-up design. Each later milestone adds one capability and none depends on a later one. M4 to M7 can be reordered freely. M7 is the most dispensable.

**Gates.** After M1 (August 2027), M2 (November 2027), and M3 (February 2028), decide three things before starting the next milestone: continue or stop, port to Android now or later (§7), and which milestone comes next.

## 4. Working method

### 4.1 Rules for working alone

- **One task in progress.** Finish and merge a task before starting the next. Half-built features are the main way solo projects stall.
- **Vertical slices.** Within a milestone, get one thin path working end to end early (the walking skeleton in M1), then widen it.
- **Core first, on the desktop.** Build and test each core operation as a command-line program before touching the app. It is faster to iterate and it keeps the core free of platform code.
- **Write the fixture before the code** for anything in the cube model. The oracle and the golden fixtures are your reviewer.
- **Keep the app shippable.** `main` always builds and passes tests. Unfinished features are compiled out, not hidden.
- **A weekly half hour.** Update the task list, note actual days against estimates, and write down any decision made that week in `DECISIONS.md`.

### 4.2 Repository layout

```text
/core            C++17 library and its command-line tools
  /include       Public C API headers
  /tests         Unit tests, golden fixtures, corpus runner
/oracle          Independent move and replay checker, different language and method
/spec            Design tokens, strings, session test vectors, fixtures
/ios             iPhone app, Swift bridge package, tests
/android         Created only if you port (§7)
/docs            TDD, this plan, DECISIONS.md, release checklists
```

### 4.3 Automation

Use Xcode Cloud or a hosted service with macOS runners. Three jobs are enough: core tests with sanitizers and oracle comparison on every push (this one can run on Linux), the iOS build with unit and UI tests on every push, and a nightly run of the full solver corpus with timings.

### 4.4 iPhone specifics

- **Core in the app.** Build the C++ core as a static library exposed through the C header, wrapped in a Swift package. Keep the C interface even though Swift can import C++ directly, because the Android port needs the same header.
- **Minimum iOS version (S0-08).** The TDD says iOS 16. Each older version you support is another device to test on your own. A higher floor also opens newer APIs: `RealityView` needs iOS 18, while iOS 16 and 17 need `ARView` in non-AR mode. Decide after the renderer spike.
- **Required SDK.** App Store uploads must be built with the Xcode and SDK Apple currently requires. The requirement has stepped up each spring, so check Apple’s upcoming-requirements page before the M1 submission in August 2027 and at every later release.
- **Privacy manifest.** Declare reasons for the required-reason APIs the app uses. System uptime (used for durations and deadlines) and user defaults are on that list.
- **Testing channel.** TestFlight internal testing works as soon as a build is uploaded. External testers need a short beta review first, so allow a few days before S1-25 and S1-26.
- **Accessibility tooling.** Use Accessibility Inspector during development and the automated accessibility audit in UI tests. Test VoiceOver, Dynamic Type at the largest size, Switch Control, and Reduce Motion by hand before each release.
- **Android-only items in the TDD** (16 KB page alignment, target API level, edge-to-edge) do not apply until the port.

### 4.5 Definition of done

1. Merged to `main` with automated tests, and CI is green.
2. For anything a user sees: checked in both themes, at the largest text size, with the screen reader, and with reduced motion. Strings come from the string file.
3. For core operations: fixtures exist and the oracle agrees where it applies.
4. The “done when” condition in the task table is demonstrated on a real device.

## 5. Milestones M0 to M2: the TDD’s release 1

`Kind` shows which hat the task needs: Core, App, Design, Test, or Release.

### M0 Foundations (19 days)

**Goal.** Prove the three things that could invalidate the plan: a legally usable solver that is fast enough on your phone, a working bridge, and a workable renderer.

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S0-01 | Repository, core CMake skeleton, Xcode project with the core as a package | Core | 2 | – | Core and app build from a clean checkout with one command each |
| S0-02 | CI: core tests with sanitizers, iOS build and tests | Release | 2 | S0-01 | A failing test blocks a merge |
| S0-03 | Solver decision: evaluate a permissively licensed two-phase implementation against writing your own. Measure latency, table size, and start-up time on your oldest iPhone. Read the licence at the commit you would pin | Core | 5 | S0-01 | Written choice in `DECISIONS.md`. 100 states solved on the phone and verified by replay |
| S0-04 | Independent move oracle and golden fixtures for all 18 moves | Test | 2 | – | Reproduces the U-turn fixture in TDD §6 |
| S0-05 | Bridge spike: C header and Swift wrapper around a stub `validate` | App | 2 | S0-01 | The app shows a structured failure returned by the core |
| S0-06 | Renderer spike: one animated turn and one seek with RealityKit in non-AR mode on your oldest iPhone | App | 3 | S0-01 | Frame pacing measured. Decision recorded: 3D in M2 as planned, or stay on the 2D player |
| S0-07 | Design tokens to Swift constants, light and dark themes | App | 1 | – | Both themes render from the token file |
| S0-08 | Decisions: minimum iOS version, iPhone only or iPad too, launch language, declared audience, monetization | Release | 1 | S0-06 | Recorded in `DECISIONS.md` |
| S0-09 | Apple Developer Program, App Store Connect record, signing, TestFlight | Release | 1 | S0-08 | A signed build installs from TestFlight |

### M1 Release 1.0 “Solve” (98 days)

**Goal.** Enter a cube by hand or by notation, get a verified solution, and follow it on a 2D net player, fully offline, with the accessibility baseline. The 2D player ships first because the TDD already requires it as a fallback, and it removes the 3D renderer from the path to a first release.

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S1-01 | Facelet and cubie model, conversions, golden fixtures (TDD §6) | Core | 4 | S0-04 | Round trips pass on random legal states |
| S1-02 | Move model, `applyMove`, identities, oracle comparison in CI | Core | 3 | S1-01 | Core and oracle agree from 200 random states |
| S1-03 | `validate` with structured failures and positions | Core | 4 | S1-01 | Each failure class in TDD §11 has a fixture and the right code |
| S1-04 | `parseMoves`, grammar version 1 | Core | 2 | S1-02 | Accept and reject tables pass |
| S1-05 | Solver integration: search, deadline, cancellation, outcome codes (TDD §7.3) | Core | 10 | S0-03, S1-02 | Corpus solved within budget on the desktop. Every outcome code reachable in tests |
| S1-06 | Tables: generation or packaging, checksum, loader, `tables_unavailable` path | Core | 3 | S1-05 | Corrupt and missing tables give the recoverable error |
| S1-07 | Replay verification, corpus generator (1,000 states plus hard set), benchmark script | Core | 4 | S1-05 | Nightly job reports p50, p95, and timeouts |
| S1-08 | C API and Swift wrapper with async calls and task cancellation | App | 4 | S0-05, S1-03 | Wrapper tests cover every status code |
| S1-09 | App shell, Solve and History destinations, themes | App | 2 | S0-07 | Navigation works. Themes switch live |
| S1-10 | Session controller as an explicit state machine, with its tests stored as JSON vectors (TDD §5.2) | App | 5 | S1-08 | All transitions covered. Stale results are ignored in tests |
| S1-11 | Persistence with Core Data: solve records, draft, schema version | App | 3 | S1-10 | A migration test to a dummy next schema passes |
| S1-12 | Solve home, first run, demo cube | App | 2 | S1-09 | A new install reaches the demo player in two taps |
| S1-13 | Face editor: large face, palette with counts, mini net, rotate face | App | 6 | S1-10 | All 54 stickers enterable. Touch targets meet the minimum |
| S1-14 | Notation entry with paste and live preview | App | 3 | S1-04 | Malformed tokens are marked with a reason |
| S1-15 | Review and failure messages, without guided fixes | App | 3 | S1-03, S1-13 | Each release 1.0 row of TDD §2.4 is reachable |
| S1-16 | Solving state: cancel, retry, stale-result guard | App | 2 | S1-05, S1-10 | Editing during a search never shows an old solution |
| S1-17 | 2D net player: transport, move list, sentence and notation styles, grip reminder, screen wake | App | 7 | S1-10 | Sentence, notation, and replay agree for all 18 moves |
| S1-18 | Solved screen, history list and replay, delete-all | App | 3 | S1-11 | A saved solve replays after an app restart |
| S1-19 | Settings: theme, instruction style, glyph overlay | App | 2 | S1-09 | Each setting persists and takes effect |
| S1-20 | Accessibility baseline: VoiceOver labels and order, Dynamic Type, glyph overlay, Reduce Motion, target sizes (TDD §4) | App | 5 | S1-17 | The whole flow is completable with VoiceOver |
| S1-21 | State restoration after process death and backgrounding | App | 2 | S1-11 | Returns to the same screen and draft |
| S1-22 | Remaining screens and states from the mockups, app icon, store screenshots | Design | 5 | – | Every release 1.0 screen has its empty and failure state drawn |
| S1-23 | Automated UI test of the main flow, screenshot tests in both themes | Test | 3 | S1-18 | Runs in CI |
| S1-24 | Manual test pass on two or three iPhones, offline fresh install, accessibility audit with Accessibility Inspector | Test | 3 | S1-20 | No blocker open |
| S1-25 | Usability check with five people and their own cubes, through TestFlight, then fix the top issues | Test | 4 | S1-18 | At least four of five solve their cube unaided |
| S1-26 | Privacy manifest, licence screen, size check, external TestFlight beta, App Store submission | Release | 4 | S1-24 | Approved by App Review |

**Checkpoint inside M1.** After S1-08, wire notation text in and solution text out through the real bridge before building any other screen. This walking skeleton is due around mid-April 2027 (week 15). If it is painful, fix the bridge design then.

### M2 Release 1.1 “3D and guided fixes” (38 days)

**Goal.** Bring release 1.0 up to the full TDD release 1 and the mocked-up design.

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S2-01 | 3D cube renderer in RealityKit: model, one material style, turn animation, orbit, show hidden faces, automatic fallback to the net | App | 10 | S0-06 | Frame-pacing target of TDD §10.1 met on your oldest iPhone |
| S2-02 | Player with the 3D cube: arrow on the turning layer, scrubber ticks, speed control | App | 4 | S2-01 | Arrow, sentence, notation, and replay agree for all 18 moves |
| S2-03 | `suggestFixes` and the invalid-state corpus (TDD §7.2) | Core | 4 | S1-03 | The seeded error is among the suggestions. Every suggestion is legal |
| S2-04 | Guided-fix screen and unsolvable-cube assistant | App | 4 | S2-03 | A single wrong sticker is fixed in two taps |
| S2-05 | Hands-free playback: auto-advance, tap anywhere, spoken moves | App | 3 | S2-02 | Pauses when the app loses focus |
| S2-06 | Haptics and sound | App | 1 | S2-02 | Honors system and in-app toggles |
| S2-07 | History export and import | App | 2 | S1-18 | Export then import on a clean install restores history |
| S2-08 | “My cube doesn’t match” recovery | App | 2 | S2-02 | Stepping back or re-entering starts a correct new solve |
| S2-09 | Landscape layout, and iPad two-pane layout if S0-08 included iPad | App | 3 | S2-02 | No orientation lock. State survives rotation |
| S2-10 | Tests, accessibility re-audit, regression, release | Release | 5 | S2-09 | Accepted by the store |

## 6. Milestones M3 to M7

### M3 Release 2.0 “Scan” (59 days)

**Goal.** Scan six faces and reach a correct review state at the rates in TDD §10. This is the riskiest milestone. Record the held-out test set first and do not tune against it.

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S3-01 | Minimal OpenCV build, pinned, size measured | Release | 3 | – | App stays within the 75 MB budget |
| S3-02 | `analyzeFrame`: grid detection, rectification, sampling, quality flags | Core | 10 | S3-01 | Fixtures pass for rotation, mirror, stride, glare, and blur |
| S3-03 | Color classification: center anchors, CIELAB distances, confidence, center-logo handling | Core | 7 | S3-02 | Meets the accuracy target on the development recordings |
| S3-04 | `buildState`, and confidence passed into guided-fix ranking | Core | 3 | S3-03, S2-03 | A seeded misread is the top suggestion in at least 80% of cases |
| S3-05 | Recordings: held-out set locked first, then development set, fixture suite, calibration script | Test | 6 | – | Thresholds are fixed from development data only |
| S3-06 | AVFoundation camera pipeline: serial analysis queue, late-frame discard, buffer lifetime, lifecycle, exposure and white-balance lock, torch | App | 6 | S3-02 | No leaked buffers in a ten-minute soak |
| S3-07 | Scan screen: guide, live overlay with glyphs, unfolding net, rotation coaching, prompts | App | 8 | S3-06 | Each quality flag shows its prompt |
| S3-08 | Auto-capture, manual shutter, permission priming and denied path | App | 3 | S3-07 | Denial leads to the face editor |
| S3-09 | Review integration: uncertain markers, per-face recapture | App | 3 | S3-04, S3-07 | A rescan replaces one face and keeps the rest |
| S3-10 | Scan study with a frozen protocol: 100 attempts, at least three people, at least four cube types | Test | 5 | S3-09 | Exact-state and completion rates reported against TDD §10 |
| S3-11 | Tests, accessibility, regression, release | Release | 5 | S3-10 | Accepted by the store |

**If the 95% target is missed.** Ship only if review plus guided fixes brings the corrected rate above the target, and state the supported lighting conditions in the app. Otherwise keep scan behind a build flag and move on to M4.

### M4 Release 2.5 “Practice” (33 days)

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S4-01 | Random-state scrambles, timer statistics, pattern data with target-state solving (TDD §7.4) | Core | 5 | S1-07 | Scramble round trip passes. Statistics match hand-computed fixtures |
| S4-02 | Practice destination and scramble view with expected-state net | App | 2 | S4-01 | A scramble is generated offline in under one second |
| S4-03 | Timer: hold to arm, inspection, penalties, sessions, screen wake | App | 6 | S4-02 | Usable with the screen reader |
| S4-04 | Statistics and trend chart | App | 4 | S4-03 | Values match the core module |
| S4-05 | Pattern library | App | 2 | S4-01 | Solving to a pattern verifies against the target |
| S4-06 | Sharing: text, image card, state as text or QR, validated import | App | 4 | S2-07 | A malformed import is rejected with a clear message |
| S4-07 | Schema migration | App | 2 | S1-11 | Upgrade keeps all records |
| S4-08 | Screen designs for practice | Design | 3 | – | Drawn before S4-02 starts |
| S4-09 | Tests, accessibility, regression, release | Release | 5 | S4-06 | Accepted by the store |

### M5 Release 3.0 “Learn” (43 days)

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S5-01 | Beginner layer-by-layer planner with stage predicates (TDD §7.5) | Core | 9 | S1-02 | Corpus solved. Every predicate holds at its boundary |
| S5-02 | Stage annotations and hint operation | Core | 4 | S5-01 | Hints stay correct after arbitrary user moves |
| S5-03 | Planner test suite on the corpus | Test | 3 | S5-01 | Runs nightly |
| S5-04 | Learn destination and staged player | App | 7 | S5-02 | Stage boundaries show on the scrubber |
| S5-05 | Hint mode | App | 2 | S5-04 | First request shows the goal, second shows the move |
| S5-06 | Lesson content: stage goals, explanations, pictures | Design | 7 | S5-02 | Every stage has reviewed copy and a picture |
| S5-07 | Verify every stage on a physical cube | Test | 3 | S5-04 | Each stage signed off or fixed |
| S5-08 | Screen designs for learning | Design | 3 | – | Drawn before S5-04 starts |
| S5-09 | Tests, accessibility, regression, release | Release | 5 | S5-07 | Accepted by the store |

### M6 Release 3.5 “CFOP” (39 days)

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S6-01 | CFOP planner: cross, F2L, OLL and PLL recognition with AUF | Core | 15 | S5-01 | Corpus solved with earlier stages preserved |
| S6-02 | Trainer case data with setup sequences and fixtures | Core | 5 | S1-02 | Every algorithm solves its case |
| S6-03 | Algorithm trainer: browse and drill | App | 6 | S6-02, S5-04 | Every case plays from its setup |
| S6-04 | CFOP lesson content | Design | 5 | S6-01 | Every stage and case has copy and a picture |
| S6-05 | Verify stages and algorithms on a physical cube | Test | 4 | S6-03 | Each item signed off or fixed |
| S6-06 | Tests, regression, release | Release | 4 | S6-05 | Accepted by the store |

**Checkpoint.** If S6-01 passes 20 days, ship the trainer alone and finish the planner in a point release.

### M7 Release 4.0 “Smart cube” (35 days)

Support one exact model that you own. Do not start until you have the cube and have confirmed you can read its protocol.

| ID | Task | Kind | Days | Depends on | Done when |
| --- | --- | --- | --- | --- | --- |
| S7-01 | Event model and state tracker: baseline, ordering, gaps, unsynchronized state (TDD §7.6) | Core | 5 | S1-02 | Fixture sequences with gaps and duplicates give the specified states |
| S7-02 | Adapter for one model, with a fixture harness including malformed packets | Core | 10 | S7-01 | 500 physical turns tracked without desynchronization |
| S7-03 | Core Bluetooth layer: discovery, connection, lifecycle, permission | App | 6 | S7-01 | Bluetooth off, denial, and disconnect each show the copy in TDD §2.4 |
| S7-04 | Pairing screen and status element | App | 3 | S7-03 | Only the supported model is offered |
| S7-05 | Player and timer integration | App | 5 | S7-02, S7-03 | Manual solving continues if the cube disconnects |
| S7-06 | Hardware testing on the firmware versions you can obtain, regression, release | Release | 6 | S7-05 | Accepted by the store. Supported firmware range published |

The TDD’s online features (its release 5) are out of scope for a single developer. They need a backend, operations, and moderation.

## 7. The Android port

A port reuses the core, the session vectors, the strings, the tokens, the designs, and the lesson content. What must be rebuilt in Kotlin is the JNI bridge, the Compose screens, the Filament renderer, the CameraX and Bluetooth layers, Room persistence, and the Play Store work. The add-on estimates below are rough, at about 55% to 75% of the iPhone application work, and assume you are as comfortable in Kotlin and Compose as in Swift.

| Port of | Add-on days | Main items |
| --- | --- | --- |
| M1 Release 1.0 | 50 | Project, CI, bridge, session controller against the existing vectors, all screens, 2D player, accessibility, store set-up, beta |
| M2 Release 1.1 | 28 | 3D renderer, guided-fix screen, hands-free, layouts |
| M3 Scan | 25 | Camera pipeline, scan screen, a reduced scan study |
| M4 Practice | 20 | Timer, statistics, patterns, sharing |
| M5 Learn | 12 | Learn destination, hint mode |
| M6 CFOP | 6 | Trainer screens |
| M7 Smart cube | 18 | Bluetooth layer, pairing, integration, hardware testing |
| **Total** | **159** | |

**When to port.** Each feature you add to the iPhone app before porting makes the port bigger. Each port you do early doubles the maintenance on everything after it. Three workable choices:

1. **Never.** Ship iPhone only. This is the only choice that finishes the whole roadmap by December 2028.
2. **After M2 (November 2027).** The port is 78 days, about 21 weeks, so the Android version would reach release 1.1 around the end of March 2028 and every later date moves by that much. From then on every milestone costs its iPhone days plus its add-on. Best if Android matters to you from the start.
3. **After M3 (February 2028).** The port is 103 days, about 28 weeks. You port once, after the riskiest feature has proved itself.

Porting everything, at any point, adds 159 days in total, about 43 weeks.

**Android requirements that do not exist on iPhone.** Plan for these when the port starts.

- **Closed test before production.** If your Play developer account is a personal one created after 13 November 2023, Google requires a closed test with at least 12 testers opted in continuously for 14 days before you can apply for production access. Recruit 15 or more so that a drop-out does not reset the clock.
- **16 KB memory pages.** The app ships native code, so every shared library must be 16 KB aligned and the table loader must not assume 4 KB pages (TDD §5.3). Add the alignment check to CI on day one of the port.
- **Target API level.** New apps must target the level Google Play currently requires. Check the requirement when the port starts.

Whichever you choose, keep the session logic expressed as JSON vectors (S1-10) and keep all cube logic in the core. Those two habits are what make a later port a translation and not a redesign.

## 8. What you cannot do alone

| Need | Why | When to arrange it |
| --- | --- | --- |
| Outside beta testers | A TestFlight beta needs real users on real cubes. Apple sets no minimum number of testers, but you need enough to find problems you cannot see yourself | Start recruiting during M0. Aim for ten or more iPhone owners with cubes by July 2027, since some will drop out |
| Usability participants | You cannot see your own app with fresh eyes | Five people with their own cubes for S1-25. Reuse some for the scan study in S3-10 |
| People who use a screen reader or have a color-vision deficiency | The audit in S1-24 finds mechanical problems, not real-use ones | One or two people before release 1.0, even informally |
| A licence opinion | If you adapt an existing solver, someone qualified should confirm the licence at the pinned commit permits a closed-source store app | During S0-03. If that is not available, write the solver yourself from Kociemba’s published description and add about ten days to S1-05 |
| A second pair of eyes on lessons | Teaching errors destroy trust | One experienced cuber to read the M5 and M6 content |
| Varied hardware | Older iPhones, small and large screens, different cube types | Borrow for test passes. Buy only the oldest iPhone you intend to support |

## 9. Checkpoints and risks

| When | Checkpoint | If it fails |
| --- | --- | --- |
| End of S0-03 | A usable solver meets speed and size on your oldest iPhone | Write your own two-phase solver. Add about 10 days |
| End of S0-06 | The 3D renderer is workable on your oldest iPhone | Keep the 2D player as the only player and drop S2-01 |
| End of M0 | Actual days against 19 estimated | Scale every later estimate by the ratio and re-read §3 |
| After S1-08 | Walking skeleton works end to end | Fix the bridge before building screens |
| End of M1 | Four of five people solve their cube unaided | Fix the player before adding 3D |
| Middle of M3 | Classification meets the target on development recordings | Narrow the supported conditions or shelve scan |
| S6-01 at 20 days | CFOP planner solves the corpus | Ship the trainer alone |

| Risk for a single developer | Mitigation |
| --- | --- |
| Scope outlasts motivation | Releases every few months, each a valid stopping point. Gates after M1, M2, and M3 |
| No reviewer catches a wrong move or a wrong lesson | Oracle, fixtures, replay verification, and physical verification are never cut |
| Stuck on an unfamiliar area such as CV or 3D | Spikes in M0. A time limit on each spike. The 2D player and the face editor mean neither 3D nor scan blocks a release |
| Illness, travel, or a busy period at work | The calendar already has 20% contingency. Nothing in the plan has a fixed date |
| Apple raises the required Xcode and SDK during the project | Check Apple’s upcoming-requirements page at the start of every milestone’s release task. Update Xcode early in a milestone, never in release week |
| Loss of the only copy | Remote repository from day one. Signing keys and store credentials backed up separately |
| Estimates are wrong | Calibrate after M0. Re-estimate the next milestone at each gate |

## 10. Decisions and their deadlines

| Decision | Decide by | Task |
| --- | --- | --- |
| First platform | Decided: iPhone | – |
| Solver: adapt or write | M0, by 12 February 2027 | S0-03 |
| Minimum iOS version, iPhone only or iPad too, launch language, declared audience | M0, by 12 February 2027 | S0-08 |
| 3D renderer or 2D only | M0, confirmed at start of M2 | S0-06 |
| Monetization. Proposed constraint from the TDD: never gate offline solving or interrupt playback | Before S1-26 | S0-08 |
| Port now, later, or never | Gates after M1, M2, M3 | §7 |
| Tables bundled or generated on first launch | During S1-06 | S1-06 |
| Order of M4 to M7 | Gate after M3 | §3 |
| Which smart cube | Before M7 | – |

## 11. If you need release 1.0 sooner

These cuts move work from M1 to M2 without weakening what ships. Together they save about 12 days.

| Cut from M1 | Saves | Consequence |
| --- | --- | --- |
| Notation entry (S1-04, S1-14) | 5 | Release 1.0 has the face editor only |
| State restoration (S1-21) | 2 | A killed app loses the draft |
| Demo cube in S1-12 | 1 | First run needs a real cube |
| Screenshot tests in S1-23 | 2 | Keep the one end-to-end test |
| Usability check with three people (S1-25) | 2 | Less evidence before launch |

**Do not cut:** the oracle and fixtures, replay verification, the accessibility baseline, or the glyph overlay. The first two are your only reviewers. The last two are what make a color-matching app usable by everyone, and retrofitting them costs more than building them in.

## 12. First ten working days

| Days | Work |
| --- | --- |
| 1–2 | Repository and builds (S0-01). Remote backup. Start recruiting testers |
| 3–4 | CI (S0-02). Move oracle and the U-turn fixture (S0-04) |
| 5–9 | Solver evaluation on the desktop, then on your oldest iPhone (S0-03) |
| 10 | Write the solver decision. Start the bridge spike (S0-05) |

## Appendix A. Change history

**Version 2.1.0.** Fixed to 40 hours a week and iPhone first. The three availability scenarios are replaced by one dated schedule from an assumed start on 4 January 2027. Tasks name the iOS frameworks, §4.4 lists iPhone specifics, and §7 is now the Android port with its Play Store requirements.

**Version 2.0.0 against version 1.0.0.**

| Area | Version 1.0.0 (nine people) | Version 2.0.0 and later (one person) |
| --- | --- | --- |
| Platforms | Both in parallel | iPhone first. The Android port is optional and costed separately |
| Schedule | 38 weeks for releases 1 to 4 on both platforms | 102 weeks at 40 hours a week for the same scope on iPhone |
| Releases | Four | Seven smaller ones, each a stopping point |
| First release | 3D player, guided fixes, notation, full release 1 | 2D player first. 3D and guided fixes follow in 1.1 |
| Core work | Runs ahead in parallel | Built inside each milestone as part of a vertical slice |
| Session conformance | Shared suite run by two teams | Tests stored as vectors, reused only if you port |
| Solver | 15 days, own or adapted | 10 days adapting a permissively licensed implementation, with writing your own as fallback |
| Render styles | Three | One |
| Usability and scan studies | 12 participants, dedicated QA | 5 participants, self-run |
| Smart cubes | Two models, compatibility matrix | One model you own |
| Online features | Design document | Out of scope |
| Process | Decision records, gate reviews, staged roles | One decisions file, one checklist per release |
