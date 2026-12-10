# Release checklist (template)

One checklist per release (Implementation Plan §1). At the start of each milestone's release
task, copy this file to `docs/releases/vX.Y.Z.md`, delete the sections that do not apply, and
tick items as you go. Keep the filled-in copy in the repository as the record of what was
checked. Relative links in this template are written for the copied location in
`docs/releases/`.

- **Version:** X.Y.Z
- **Milestone:** M_ "Name"
- **Release task:** S_-__
- **Build number:**
- **Commit:**
- **Devices tested:** model, iOS version, for each

## 1. At the start of the milestone

- [ ] Check Apple's upcoming-requirements page for the required Xcode and SDK. If it changes,
      update Xcode now, never in release week (Plan §4.4, §9).
- [ ] Re-read the decisions in [DECISIONS.md](../DECISIONS.md) that this milestone depends on.

## 2. Scope

- [ ] Every task in the milestone meets its "done when" condition on a real device (Plan §4.5).
- [ ] `main` builds and CI is green: core tests with sanitizers, oracle comparison, iOS unit
      and UI tests.
- [ ] Unfinished features are compiled out, not hidden.
- [ ] No blocker issues open.

## 3. Correctness

- [ ] Golden fixtures and the independent move oracle agree for all 18 moves.
- [ ] Every solution in the corpus is verified by replay; nightly corpus run is green.
- [ ] Solver corpus results recorded: p50 and p95 latency, timeouts, HTM p50 and p95
      (TDD §10.1).
- [ ] Solver tables load on a store-equivalent build; checksum verified; a corrupt and a
      missing table each give the recoverable error.
- [ ] Session test vectors pass, and restoration works after process death and backgrounding
      at every session state (TDD §5.2, §11).
- [ ] Persistence: migration from the previous release's schema keeps all records.

## 4. Device pass

- [ ] Oldest supported iPhone, and one recent iPhone (and an iPad, if D-007 includes it).
- [ ] Fresh install in airplane mode: manual entry, validation, solving, and playback all work
      (TDD §10.1 offline reliability).
- [ ] Performance targets in TDD §10.1 that apply to this release, measured on the oldest
      iPhone and recorded here.
- [ ] Denied permissions, backgrounding, rotation, and rapid edits during a search behave as
      specified (TDD §11).

## 5. Design and accessibility

- [ ] Every screen checked in light and dark themes and at the largest text size; screenshot
      tests pass in both themes.
- [ ] All user-facing text comes from the string file; every failure shows its TDD §2.4 copy
      and a next step.
- [ ] Automated accessibility audit in UI tests passes; Accessibility Inspector pass done.
- [ ] By hand: VoiceOver completes every flow, Dynamic Type at the largest size, Switch
      Control, Reduce Motion.
- [ ] Glyph overlay checked in a color-vision-deficiency simulation; colour is never the only
      channel.
- [ ] Touch targets meet the minimum size.

## 6. Privacy, licences, and size

- [ ] Privacy manifest declares a reason for every required-reason API used by the app and its
      dependencies (system uptime, user defaults, file timestamps). `make privacy-check` (also in
      CI) compares the manifest with the sources.
- [ ] Declared permissions match actual use.
- [ ] No image buffers, cube identifiers, or raw BLE packets in logs (TDD §9).
- [ ] Dependencies pinned; their redistribution terms checked; licence screen generated from the
      pinned set.
- [ ] App Store privacy details ("nutrition label") match actual data use.
- [ ] Download size ≤ 75 MB per device, compressed (TDD §10.1). `make size-check` gives a
      zip estimate; confirm in App Store Connect's size report for the uploaded build.

## 7. Versioning

- [ ] `CHANGELOG.md` `Unreleased` section is complete and written for users.
- [ ] Internal format versions bumped where they changed (see [VERSIONING.md](../VERSIONING.md)).
- [ ] `scripts/bump_version.py X.Y.Z` run; release commit made.
- [ ] Marketing version equals `VERSION`; build number higher than any previous upload.

## 8. Beta

- [ ] Internal TestFlight build installed and smoke-tested.
- [ ] External TestFlight: allow a few days for beta review (Plan §4.4).
- [ ] Testers' top issues triaged; blockers fixed.

## 9. Store submission

- [ ] Screenshots for the required device sizes, from the current build.
- [ ] Description, keywords, and "What's New" (from the changelog).
- [ ] Privacy policy URL and support URL are live.
- [ ] Age rating matches D-009.
- [ ] Submitted; approved by App Review.

## 10. After release

- [ ] Tag the uploaded commit `vX.Y.Z` and push the tag.
- [ ] Record actual days against estimated days for the milestone (Plan §2, §9).
- [ ] At a gate (after M1, M2, M3): decide continue or stop, the Android port (D-012), and the
      next milestone (D-013). Record in [DECISIONS.md](../DECISIONS.md).

## Milestone-specific items

Keep the block for this release, delete the others.

**M1 0.2.0 "Solve"**

- [ ] Usability check: at least four of five people solve their own cube unaided (S1-25).
- [ ] At least one screen-reader user or person with a colour-vision deficiency has tried it
      (Plan §8).
- [ ] Privacy manifest, licence screen, and size check done (S1-26).
- [ ] Monetization decided (D-010).

**M2 0.3.0 "3D and guided fixes"**

- [ ] 3D player meets the frame-pacing target on the oldest iPhone, with automatic fallback to
      the net player.
- [ ] Arrow, sentence, notation, and replay agree for all 18 moves.
- [ ] Every guided fix yields a legal state; the seeded error is among the suggestions.
- [ ] Export then import on a clean install restores history.

**M3 0.4.0 "Scan"**

- [ ] Scan study run with the frozen protocol; exact-state and completion rates reported
      against TDD §10 (S3-10).
- [ ] If the 95% target is missed: ship only if review plus guided fixes brings the corrected
      rate above it, and state supported lighting in the app (Plan §6 M3).
- [ ] No leaked camera buffers in a ten-minute soak; camera stops when leaving the screen.
- [ ] OpenCV build pinned and within the size budget.

**M4 0.5.0 "Practice"**

- [ ] Scramble round trip passes; statistics match hand-computed fixtures including penalties.
- [ ] Malformed imports rejected with a clear message.

**M5 0.6.0 "Learn"** and **M6 0.7.0 "CFOP"**

- [ ] Every stage (and every trainer case) verified on a physical cube.
- [ ] Lesson content reviewed by an experienced cuber (Plan §8).

**M7 0.8.0 "Smart cube"**

- [ ] Disconnects, gaps, duplicates, and malformed packets tested on real hardware.
- [ ] Manual solving continues if the cube disconnects.
- [ ] Supported firmware range published.

**Android (only if ported)**

- [ ] Every shared library 16 KB aligned; app tested on a 16 KB emulator image.
- [ ] Targets the API level Google Play currently requires.
- [ ] Closed test with at least 12 testers for 14 days completed (first production release).
