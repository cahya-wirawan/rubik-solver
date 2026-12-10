# M1 (release 0.2.0, "Solve"): from a green main to App Review

S1-24, S1-25 and S1-26 need people, devices and the paid Apple Developer Program (#9). They
can't finish in CI. This page lists what is ready and what is left, in order.

## Ready

- **Automated tests:** core, oracle, session conformance, persistence, and the app's unit and
  UI tests. The UI tests cover the main flow, every TDD §2.4 release 1 row, restoration, and
  every screen state in both themes. An accessibility audit runs at the default and the
  largest text size.
- **Privacy manifest** checked against the sources (`make privacy-check`, in CI). No tracking
  and no collected data. Required-reason APIs: UserDefaults (CA92.1) and system boot time
  (35F9.1).
- **Licence screen:** Settings › Data › Open-source licences shows every `licenses/*.txt` in full.
- **Size:** `make size-check` on 2026-12-10 measured 2.7 MB on disk and 0.7 MB compressed,
  against a 75 MB budget.
- **Store screenshots:** `make store-screenshots` (6.9-inch simulator, both themes). The app
  icon comes from `make app-icon`.

## S1-24: manual pass (2–3 iPhones)

Use a fresh install from a Release build, offline (airplane mode) from the first launch:

1. First run: coach, then glyph switch. Enter a real scrambled cube with the face editor.
   Review, solve, follow every move on the physical cube, and reach Solved.
2. Type a scramble and paste one. Check that a rejected token explains itself.
3. Hit each failure message by hand: too many of a colour, a twisted corner, a flipped edge.
4. Kill the app in the editor, in review, mid-solve and mid-playback. Relaunch and land on the
   same screen.
5. History: replay, swipe to delete, Settings › Delete all data.
6. Accessibility, with Accessibility Inspector and the device. Steps are in
   `docs/accessibility.md` › Manual: VoiceOver through the whole flow, largest text size,
   Switch Control, colour-filter simulation with the glyph overlay, and Reduce Motion.
7. Both themes, and German (`Settings › Language`). A native speaker reviews the German
   strings.

Record findings as issues. A blocker stops the release.

## S1-25: external TestFlight beta (5 testers)

Needs #9 (paid enrolment) and a signed upload (`make archive && make upload`, see
`docs/apple-setup.md`). Beta App Review is needed for external testers.

- **What to test:** "Enter your scrambled cube with Enter colours or Type a scramble, then
  follow the solution on your cube. Tell us where you got stuck."
- **Feedback:** TestFlight screenshots and feedback. Target the TDD §10 first-solve usability
  goal.

## S1-26: App Store submission

Draft metadata, to finalize with the user:

- **Name:** open; the trademark check is still pending. Avoid "Rubik's" in the name.
- **Subtitle:** "Solve any 3×3 cube offline"
- **Description:** enter the cube by colours or notation, check it, get a short solution,
  and follow it move by move in plain sentences. Works offline, no account, nothing leaves
  the phone.
- **Category:** Education (secondary: Games › Puzzle). **Age rating:** 4+.
- **App Privacy:** Data Not Collected.
- **Export compliance:** no non-exempt encryption (`ITSAppUsesNonExemptEncryption` is
  already NO in Info.plist).
- **Review notes:** no login; "Try a demo cube" on the Solve tab shows the whole flow
  without a physical cube.

Fill in `docs/releases/v0.2.0.md` from `docs/release-checklist.md` before submitting.
