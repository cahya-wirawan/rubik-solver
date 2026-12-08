# Technical Design Document
## Rubik’s Cube Solver for iOS and Android

**Document reference** Google ADK-TDD-RUBIK-001  
**Status** Proposed for architectural and design review  
**Version** 2.0.0  
**Original authors** Lead Mobile Architect & Core Algorithms Engineer  
**Revised** 8 December 2026  
**Platform baseline** iOS 16+ deployment target built with the store-required SDK (currently Xcode 26 and the iOS 26 SDK), Android 10+ (API 29) targeting API 36, Swift and SwiftUI, Kotlin and Jetpack Compose, shared C++17 core  
**Changes from 1.1.0** Summarized in Appendix A. Sections 2, 3, and 4 are new. The former sections 2 to 10 are now sections 5 to 13.

## 1. Goals, audiences, and release scope

The app captures or accepts a standard 3×3×3 cube state, checks whether it is reachable with legal turns, and generates a verified solution. Users can follow the moves in a 3D player and a text list. The core workflow runs offline without an account.

### 1.1 Experience principles

These principles decide trade-offs in every later section.

1. **A first solve in minutes.** A new user reaches a verified solution without an account, a tutorial wall, or a permission prompt they did not trigger.
2. **Never guess silently.** The app shows what it read, what it is unsure about, and what would fix it. Every change to the cube state is an explicit user action.
3. **Every error names a next step.** No failure ends in a dead end or an error code alone.
4. **Colour is never the only channel.** Every sticker, palette chip, and instruction is also available as a glyph, a name, or text.
5. **One hand is holding a cube.** Primary controls are reachable with one thumb, and playback can run hands-free.
6. **The cube is the interface.** Chrome stays quiet and uses platform-native components. Visual richness goes into the cube, its motion, and its feedback.
7. **Offline is the product.** Nothing in the solve, learn, or practice flows waits on a network.

### 1.2 Audiences

| Audience | Needs | Design response |
| --- | --- | --- |
| First-time solver with a scrambled cube | Fast capture, plain language, forgiving recovery | Camera scan, arrows with sentence instructions, a “my cube doesn’t match” recovery path |
| Learner | To understand the solve as well as finish it | Stage-annotated walkthroughs, hint mode, algorithm trainer |
| Speedcuber | Scrambles, timing, statistics, fluent notation | Notation entry, random-state scrambles, timer with trimmed averages, compact notation mode |
| People using assistive technology or with colour-vision deficiency | Access without relying on colour, sight, fine motor control, or motion | Requirements in §4, applied to every release |

### 1.3 Release scope

| Proposed delivery | User-facing capabilities | Exit criteria |
| --- | --- | --- |
| 1. Offline solver | Face editor and notation entry, validation with guided fixes, Kociemba solving, 3D and text playback with hands-free mode, local history, first-run flow, design system, accessibility baseline | Independent move fixtures, solver corpus, offline and device tests pass. Accessibility audit and first-solve usability target (§10) are met |
| 2. Guided camera scan | Six-face acquisition with auto-capture, confidence feedback, review, rescan, and manual correction | Exact-state and scan usability targets are met on physical cubes |
| 3. Teaching and practice | Beginner and CFOP walkthroughs, hint mode, algorithm trainer, random-state scrambles, timer and local statistics, pattern library, sharing | Teaching stage tests pass. Scramble, timer, and pattern fixtures pass |
| 4. Smart cubes | Model-specific BLE capture, live tracking in the player and timer | A hardware compatibility matrix passes on named models |
| 5. Optional online features | History sync, leaderboards, multiplayer, and tutorial media | Separate backend design and acceptance criteria approved |

Version 1.1.0 bundled smart cubes with teaching. They are separated here because BLE support depends on hardware access and vendor protocols, and should not block teaching content that needs neither.

The scope covers six distinct center colors and fixed-center cubes. The user’s center colors define the palette. Sticker patterns that encode orientation and non-3×3 puzzles are outside this design. “Google ADK” is retained in the document reference. The runtime design consists of native clients and a shared library and requires no agent framework.

## 2. Product experience

### 2.1 Navigation

Use four top-level destinations: **Solve**, **Learn**, **Practice**, and **History**, with Settings reachable from the Solve and History headers. Use a bottom tab bar on phones and a sidebar or navigation rail on tablets and unfolded foldables. Ship only the destinations that have content. Release 1 shows Solve and History. Learn and Practice appear with release 3. Do not show disabled or “coming soon” tabs.

### 2.2 First run

- Open directly on Solve with a slowly orbiting 3D cube and the entry actions: **Scan** (from release 2), **Enter colours**, and **Type a scramble**. No account, no sign-in, no multi-page carousel.
- Offer **Try a demo cube** so a user without a cube at hand can see the player. The demo uses a fixed scramble applied to the solved state.
- Show a three-step coach overlay the first time an entry flow opens: choose a top and front color, keep that grip, and never turn a layer while entering. It is skippable and replayable from Settings.
- Request camera access only when the user taps Scan. Precede the system prompt with one sentence stating that frames are analyzed on the device and never stored or sent.

### 2.3 Screens and states

| Screen | Purpose and key elements | Empty, waiting, and failure states |
| --- | --- | --- |
| Solve (home) | Entry actions, resume card for an unfinished draft, last three solves | With no history, show the demo action in place of recent solves |
| Scan | Live preview, guide frame, live classified overlay with glyphs, unfolding net that fills as faces are captured, next-face coach animation, torch toggle | Low light, glare, blur, and unstable framing each have a one-line prompt. Permission denied offers the face editor and a link to system settings |
| Face editor | One large 3×3 face at a time with a palette row and a mini net as the navigator. Centers are fixed and labelled. Rotate-face control. Remaining count per color | Counts above nine are flagged on the palette chip as the user types, before full validation |
| Notation entry | Text field with a move keypad, live 3D preview of the resulting state, paste support | Unsupported or malformed tokens are underlined with the reason. The preview holds the last valid prefix |
| Review | Six oriented grids, uncertain stickers marked, original front and up reference, Solve button | Validation failures show the message and action from §2.4, plus guided fixes from §7.2 |
| Solving | Indeterminate progress on the cube itself. Cancel is always available | After 1 s show “Still working”. On timeout offer Retry with a longer budget |
| Player | 3D cube, grip reminder, current move as arrow, sentence, and notation, transport controls, scrubber with one tick per move, speed control, move list | “My cube doesn’t match” opens recovery (§8) |
| Solved | Brief celebration, move count, save confirmation, actions: New solve, Learn this method, Share | With reduced motion, replace the celebration animation with a static badge |
| History | Local records with source, date, method, and move count. Tap to replay | Empty state explains that solves are stored only on the device and offers the demo |
| Settings | Theme, cube color rendering and glyphs, instruction style, playback defaults, haptics, sound, speech, data export and deletion, licences | Deleting all data asks for confirmation and states that it cannot be undone |

The face editor replaces a full unfolded net as the editing surface. A twelve-column net on a 360 dp phone leaves roughly 30 dp per sticker, below the platform touch-target minimums in §4. The net remains as a navigator and overview.

### 2.4 Failure messages and recovery

Map every structured outcome from the core to a title, an explanation, and a primary action. Wording below is the reference copy for English.

| Condition | Title | Explanation shown to the user | Primary and secondary action |
| --- | --- | --- | --- |
| Sticker count wrong | “Too many {color} stickers” | Each color appears nine times. The faces with extra {color} are highlighted | Review highlighted faces · Rescan a face |
| Unknown or duplicate piece, reflected corner | “This piece can’t exist” | The highlighted corner or edge has a color combination no cube has | Fix this piece · Show suggestions |
| Twist, flip, or parity failure | “This cube can’t be solved by turning” | A sticker may have been read wrongly, or a piece on the cube has been twisted or reassembled | Show suggestions · “My cube really looks like this” (§7.2) |
| `budget_exhausted` without result | “Still searching” | This one is taking longer than usual | Retry with more time · Cancel |
| `tables_unavailable` | “Solver data needs repair” | The solver’s data file failed its check | Repair now (re-verify or regenerate on device) · Help |
| `internal_error` | “Something went wrong” | The solution failed its safety check and was discarded. Your cube state is kept | Try again · Copy diagnostic ID |
| Camera permission denied | “Camera is off for this app” | You can still enter colors by hand | Enter colours · Open settings |
| Bluetooth off, denied, or unsupported firmware | “Can’t use this cube’s sensors” | States the specific cause | Continue without smart cube · Open settings |

### 2.5 Feature catalogue

| Feature | Description | Release |
| --- | --- | --- |
| Face editor | Large single-face editing with mini-net navigation, counts, and rotate-face | 1 |
| Notation entry | Type or paste a scramble in outer-face notation (§6) | 1 |
| Guided fixes | Ranked suggestions that would make an invalid state legal, applied only on user choice (§7.2) | 1 |
| Unsolvable-cube assistant | Explains which physical correction a twisted or misassembled cube needs (§7.2) | 1 |
| Player | Arrows, sentence or notation instructions, scrubber, speed, back and seek | 1 |
| Hands-free playback | Auto-advance with adjustable dwell, tap-anywhere advance, screen kept awake, optional spoken moves | 1 |
| Local history and replay | Saved solves with export and delete | 1 |
| Themes | Light, dark, and system. Selectable cube render style and glyph overlay | 1 |
| Camera scan | Auto-capture, live overlay, per-face rescan | 2 |
| Beginner and CFOP walkthroughs | Stage-annotated solutions with explanations | 3 |
| Hint mode | Reveals only the next move or the next stage goal | 3 |
| Algorithm trainer | Browse and drill OLL and PLL cases on the 3D cube | 3 |
| Random-state scrambles | Generated on device from the solver (§7.4) | 3 |
| Timer and statistics | Inspection, penalties, best, mean, ao5, ao12, trend chart | 3 |
| Pattern library | Solve from the current state to a named pattern such as checkerboard or superflip (§7.4) | 3 |
| Sharing | Solution as text or image card. Cube state as text or QR for import | 3 |
| Widgets and shortcuts | Home-screen timer start and scan shortcuts through platform app-intent APIs | 3 |
| Smart-cube tracking | Live state in player and timer on supported models | 4 |

## 3. Visual and interaction design system

### 3.1 Platform expression

Each client looks native to its platform and shares one brand layer: the cube rendering, the accent color, iconography, motion timings, and copy.

- **iOS.** Use standard SwiftUI navigation, tab, toolbar, and sheet components and let the OS supply its material. Builds made with the iOS 26 SDK adopt Liquid Glass on these components on iOS 26 and later, and earlier materials on iOS 16 to 18. Test both appearances. Do not hand-draw glass effects or place translucent material over the cube or instruction text.
- **Android.** Use Material 3 components and theming in Compose. Adopt Material 3 Expressive components only where they are stable in the pinned Compose Material 3 version. Draw edge to edge and handle insets and predictive back, which are default behaviors at the required target level. Offer wallpaper-based dynamic color as an opt-in setting. The default is the brand scheme so that chrome never competes with sticker colors.

### 3.2 Tokens

Define tokens once in a shared JSON source and generate Swift and Kotlin constants from it. Contrast figures are computed WCAG 2 ratios against the listed surface.

| Token | Light | Dark | Notes |
| --- | --- | --- | --- |
| Surface | `#FAFAF8` | `#111114` | Calm neutral so the cube carries the color |
| Text primary | `#1B1B1F` (16.4:1) | `#EDEDF0` (16.1:1) | |
| Text secondary | `#5C5C66` (6.3:1) | `#A3A3AD` (7.5:1) | |
| Accent | `#5A3FD9` (6.4:1) | `#B8A9FF` (9.1:1) | Violet is chosen because it is not a sticker color. Text on accent is white in light theme and `#111114` in dark theme |
| Error | `#B3261E` (6.3:1) | `#FFB4AB` (11.1:1) | Always paired with an icon and text |
| Success | `#1E6B3A` (6.2:1) | Lightened equivalent, verify ≥4.5:1 | |
| Cube body | `#1B1B1F` | `#1B1B1F` with rim highlight `#6E6E78` (3.7:1 on dark surface) | The rim keeps the cube silhouette visible in dark theme |
| Sticker render palette | White `#F4F4F2`, yellow `#FFD60A`, red `#D9303C`, orange `#FF7A1A`, blue `#2563EB`, green `#1FA85A` | Same | Each is ≥3.3:1 against the cube body. Glyphs are white on red and blue (≥4.7:1) and `#1B1B1F` on the other four (≥5.5:1). Palette chips outside the cube carry a body-colored outline |

Additional scales: spacing on a 4-point grid, corner radii of 8, 12, 20, and 28, and sticker corner radius at 18% of the sticker edge. Use the system UI typeface with platform text styles so user text-size settings apply. Use tabular digits for the timer and a monospaced face for notation at body size or larger. Display the prime as `′` and keep ASCII `'` in stored data.

The render palette is how the app draws stickers. It is separate from the scanned palette in §7.1, which is fitted to the physical cube. Red and blue from common physical-cube color references fall below 3:1 against a dark cube body, so the render palette uses lighter values. Red and orange remain close for many viewers, which is one reason glyphs are required (§4).

### 3.3 Cube rendering

- Render a rounded-cubie model with soft key and fill lighting, a contact shadow, and physically plausible but restrained materials. Offer **Stickered**, **Stickerless**, and **Flat (high clarity)** styles. Flat disables lighting variation so sticker colors match the palette exactly.
- Keep the default camera at a three-quarter view that shows U, F, and R. Provide a one-tap **Show hidden faces** control that mirrors or unfolds the view, so users never need to orbit to check L, B, or D.
- Draw the move arrow on the turning layer in the accent color with a body-colored outline. Dim non-moving layers slightly during a turn.
- Fall back to a 2D net player if the 3D renderer fails to initialize or frame pacing stays below target on a device. The net player is also the test oracle for playback.

### 3.4 Motion, haptics, and sound

| Event | Motion | Haptic | Sound (off by default) |
| --- | --- | --- | --- |
| Quarter turn at 1× | 280 ms ease-in-out, 400 ms for a half turn | Light tick on commit | Soft click |
| Face captured in scan | Face flies into the net, 350 ms | Medium tick | Shutter-like tick |
| Validation failure | Affected stickers pulse twice | Warning pattern | None |
| Solved | Confetti burst under 1.5 s that does not block input | Success pattern | Short chime |

Scale turn durations by the playback speed setting from 0.5× to 3×. When the system reduced-motion setting is on, replace turns with an instant commit plus a brief highlight of the moved layer, and replace celebrations with static badges. Honor system haptic settings and provide in-app toggles for haptics, sound, and speech.

### 3.5 Adaptive layout

Support portrait and landscape on phones, and resizable windows, split view, and foldable postures on larger devices. Do not lock orientation. On compact width, stack the cube above the controls with transport controls in the bottom third. On medium and expanded widths, place the cube and the move list or lesson text side by side. Preserve state across rotation, resize, and fold changes.

### 3.6 Language and tone

Write in plain, direct sentences at a general reading level. Offer two instruction styles: **Sentences** (default for new users), such as “Turn the right layer upward”, and **Notation**, such as `R`. Show both when space allows. Explain notation once in a glossary reachable from the player. Never blame the user in error copy. Name colors in text wherever a color is referenced.

## 4. Accessibility, inclusion, and localization

Accessibility requirements apply from release 1 and are release gates (§11).

| Area | Requirement |
| --- | --- |
| Color independence | Every sticker can show a distinct glyph per palette color. Palette chips show glyph and color name. Review and error screens name colors in text. The glyph overlay is offered during first run and available in Settings. Camera scan doubles as an aid for users who cannot distinguish sticker colors, so its review screen must be fully usable by name and glyph |
| Contrast | Text meets 4.5:1 and meaningful non-text elements meet 3:1 in both themes. Sticker boundaries rely on the cube body gap and outline, never on adjacent sticker colors |
| Screen readers | VoiceOver and TalkBack labels for every sticker as “{face}, row {r}, column {c}, {color}”. The editor grid is navigable by row and column. The player announces each move sentence on commit. The 3D view exposes a summary and defers to the move list for detail |
| Text scaling | All text follows system text size up to the largest accessibility sizes without truncating instructions. Layouts reflow rather than shrink text |
| Touch and motor | Targets are at least 44×44 pt on iOS and 48×48 dp on Android. No action requires a multi-finger or timed gesture. Orbit and pinch have button equivalents. Full support for Switch Control and Switch Access |
| One-handed and hands-free | Transport controls sit in the thumb zone. Auto-advance, tap-anywhere advance, and optional spoken moves cover users who need both hands on the cube |
| Voice | Rely on platform Voice Control and Voice Access through accurate labels. Do not add custom speech recognition, which would require a microphone permission the product otherwise does not need |
| Motion and sensory | Honor reduced motion. No flashing content. No information is conveyed by sound or haptics alone |
| Cognitive load | One primary action per screen. Stepwise playback by default. No time limits outside the timer feature |

**Localization.** Externalize all strings with plural and gender support from release 1. Localize color names, face names, and move sentences. Never localize notation tokens. In right-to-left locales, mirror layout and navigation but keep the cube net, move order, scrubber direction of time, and notation left to right, and document this exception. Test with a pseudo-locale that expands strings by 40% and with one right-to-left locale before each release. The launch language set is a product decision (§12).

## 5. Architecture and ownership

| Component | Responsibilities |
| --- | --- |
| Shared C++17 library | Faces and cubies, canonical move model, notation parser, legality checks, guided-fix search, solver, solution replay, random-state sampler, OpenCV scanning operations, and later teaching strategies |
| iOS application | SwiftUI screens, AVFoundation, RealityKit in non-AR mode, Core Bluetooth for supported devices, and Core Data for persisted records |
| Android application | Compose screens, CameraX, a Filament renderer subject to device profiling, Android BLE for supported devices, and Room for persisted records |
| Platform session controller | Serializes UI, camera, solver, and BLE events. Owns draft state, revision IDs, request cancellation, active playback, and lifecycle transitions. Implements the shared session specification in §5.2 |
| Design tokens and copy | One versioned token file and one string source generate platform constants and resources |
| Release assets | Versioned solver tables packaged with the app, or generated on device at first use if §12 selects that option, and loaded into immutable storage for the core |

Use a narrow C-compatible interface for iOS and thin JNI wrappers over the same types and status codes for Android. Pass fixed-width enums, explicit lengths and strides, and handles with documented lifetimes. Translate native exceptions inside the boundary. Camera buffers may be borrowed only for the duration of a synchronous call while the platform buffer is retained or locked. Asynchronous work must own its inputs. Copy small state and result payloads across the bridge. Run CV, solver initialization, and searches off the UI thread.

### 5.1 Core operation contracts

| Operation | Input | Result |
| --- | --- | --- |
| `validate` | 54 canonical facelets | Validated cubies or structured validation failures with relevant positions |
| `parseMoves` | UTF-8 text, grammar version | Typed move list or the index and reason of the first rejected token |
| `applyMove` | Valid state and typed move | New canonical state |
| `suggestFixes` | Invalid facelets, optional per-sticker confidence | Up to three ranked candidate edits, each producing a fully legal state (§7.2) |
| `solve` | Validated state, optional validated target state, deadline budget, optional move-length preference, cancellation token | Verified move list or structured outcome |
| `randomState` | Seed | Uniformly sampled legal state |
| `analyzeFrame` | Borrowed image planes, format, dimensions, strides, rotation, and ROI | Candidate grid, sample statistics, and quality flags |
| `buildState` | Six oriented grids and the center palette | Candidate facelets with per-sticker confidence and review hints |

Keep solver work bounded to one active solve per session. Tag each result with the input revision and request ID. Ignore stale results after an entry edit, source switch, reset, or superseding request. Camera analysis has an independent bounded queue. Playback always starts from the immutable state that produced its solution.

### 5.2 Shared session specification

The session controller is written twice, in Swift and in Kotlin. To keep the two behaviorally identical, define its states, events, and transitions in one versioned specification and ship conformance vectors as JSON: an initial state, an event sequence, and the expected state and effects. Both platforms run the same vectors in CI.

```mermaid
stateDiagram-v2
    [*] --> Home
    Home --> Entry: start or resume
    Entry --> Review: six faces assembled
    Review --> Entry: edit or rescan
    Review --> Review: validation failed
    Review --> Solving: confirm valid state
    Solving --> Review: failure or cancel
    Solving --> Player: verified solution for current revision
    Player --> Review: cube does not match
    Player --> Solved: last move committed
    Solved --> Home
```

**Restoration.** Persist the draft (facelets, per-face confirmation, source, revision, and frame reference) on every committed edit, and the player position on every committed move. After process death, backgrounding, or a configuration change, restore to the same screen with the same draft. Never persist camera frames. A restored `Solving` state restarts the request under a new request ID.

### 5.3 Platform and store compliance

- **Apple SDK.** App Store uploads must be built with the current required Xcode and SDK, which is Xcode 26 with the iOS 26 SDK since 28 April 2026. Plan for the annual step-up. The deployment target can stay lower than the build SDK.
- **Apple privacy manifest.** Declare approved reasons for required-reason APIs used by the app and its dependencies. System uptime clocks are in that category and this design uses them for durations and deadlines. File timestamps and user defaults are also listed and are likely to be used.
- **Android target level.** New apps and updates on Google Play must target Android 16 (API 36). Follow the behavior-change lists for that level, including large-screen resizability.
- **Android 16 KB pages.** The app ships native code, so every shared library, including OpenCV and Filament, must be 16 KB aligned. Build with an NDK that aligns by default or set the linker page-size flag, check ELF alignment in CI, and test on a 16 KB emulator image. The table loader must query the runtime page size and must not assume 4096 bytes when memory-mapping assets.
- **Audience and age rating.** A puzzle app attracts children. Decide the declared audience before store submission (§12), since it constrains analytics, advertising, and online features.

## 6. Canonical cube state and legality

**Frame.** Choose adjacent physical centers as `U` and `F`. In that reference pose, `R` is the user’s right with `F` facing them and `U` on top. The other centers are assigned by their physical positions. Keep the same frame throughout the session, including rescans and playback. Map observed sticker colors to face letters using the fitted center palette.

**Default color scheme.** Flows that start without a physical cube (notation entry, demo, scrambles, patterns, trainer) use a default assignment of white `U`, green `F`, red `R`, blue `B`, orange `L`, and yellow `D`. The user can change it in Settings.

**Facelet format.** Use 54 ASCII symbols in face order `URFDLB`. Each face occupies nine consecutive positions, indexed row-major from its top left as viewed from outside. The table defines image orientation after device rotation and mirror correction. Use the same convention in the face editor, mini net, and solver adapter.

| Face | Neighbor at image top | Neighbor at image right |
| --- | --- | --- |
| U | B | R |
| R | U | B |
| F | U | R |
| D | F | R |
| L | U | F |
| B | U | L |

**Cubies.** Store piece-at-position permutations and orientations as `cp[8]`, `co[8]`, `ep[12]`, and `eo[12]`. Use ordered corner positions `URF UFL ULB UBR DFR DLF DBL DRB` and edge positions `UR UF UL UB DR DF DL DB FR FL BL BR`. For each position the ordered sticker slots follow its name, with the exact facelet indices fixed by the reference mapping in §13. Corner orientation is the slot index of the piece’s U/D sticker in the ordered position tuple. The remaining two stickers must match cyclic order. Edge orientation is 0 for an ordered match and 1 for a reversed match.

**Golden fixture.** Applying one clockwise U turn to the solved cube produces the six face blocks `UUUUUUUUU BBBRRRRRR RRRFFFFFF DDDDDDDDD FFFLLLLLL LLLBBBBBB` in serialization order. Spaces are shown for readability.

**Moves.** Internally store a face and a count of clockwise quarter-turns from outside that face. Emit `R`, `R2`, and `R'` for one, two, and three quarter-turns. Count all outer face turns as one move each in the half-turn metric (HTM). Camera orbit and physical regrips leave cube state unchanged.

**Notation grammar (version 1).** `parseMoves` accepts whitespace-separated tokens matching `[URFDLB](2|')?`. It normalizes the typographic prime and right single quote to `'`, ignores surrounding whitespace and line breaks, and caps input at 200 tokens. It rejects wide moves, slice moves, and whole-cube rotations with a reason that names the unsupported token, until §7.5 defines their typed representation. The parsed sequence is applied to the solved state in the canonical frame.

Validate in this order and invalidate any previous solution on input changes.

1. Require 54 symbols from the allowed alphabet, correct canonical center letters at the six center indices, and nine stickers per symbol. Raw acquisition also requires six distinct physical centers.
2. Decode every edge and corner by its color identities and orientation. Require each legal piece exactly once. Reject unknown or duplicate pieces and reflected corner triples before checking orientation sums.
3. Require an even sum of edge flips and a corner twist sum divisible by three.
4. Require the corner and edge permutations to have equal parity. With the preceding checks, this characterizes reachability for the supported fixed-center cube.

Expose missing or duplicated faces, unknown stickers, illegal piece combinations, and unreachable states as separate UI errors using the copy in §2.4. When an invariant fails, show guided fixes and flagged or low-confidence areas. A global invariant usually cannot identify a unique misread sticker.

## 7. Component design

### 7.1 Guided scanning and manual input

1. **Establish orientation.** Start by asking the user to hold the cube with their chosen front and up centers at the reference pose. Prompt in capture order `F → R → B → L → U → D`, independently of serialization order. For the four side faces, rotate the whole cube, keeping the original U center on top. Return to the reference pose before tilting to each of U and D. Show which adjacent center must be at the top and right, and play a short looped animation of the required whole-cube rotation between captures. Warn against twisting layers between captures. If the user loses the pose or moves a layer, offer recapture of the affected face when the frame is known or restart the scan.
2. **Detect and sample.** Use a guided ROI and detect a perspective quadrilateral consistent with a 3×3 grid. Rectify it with a homography. Use luminance for geometry, and sample the interior of each cell from color pixels. Sample center cells from an annulus or with outlier rejection, because center stickers often carry a logo. Reject glare, severe blur, clipping, and unstable geometry. Use robust sample statistics across several frames. Normalize sensor rotation, account for row and pixel stride and YUV range, and present an unmirrored grid.
3. **Capture.** When geometry and samples are stable for a calibrated number of frames, lock exposure, white balance, and focus, capture automatically, and confirm with the haptic and motion in §3.4. Provide a manual shutter as an alternative and a setting to disable auto-capture. Offer a torch toggle and prompt for it in low light.
4. **Classify across the session.** Use all six center samples as adaptive palette anchors. Compare each sticker with those anchors in CIELAB using calibrated distances and confidence margins. Account for illumination changes between captures. Preview tentative colors with glyphs while the palette is incomplete. Keep poor or ambiguous samples unresolved and offer a rescan or manual correction.
5. **Review and validate.** Show the six oriented grids, uncertain stickers, and the original front/up reference. Tapping a face opens it in the face editor or recaptures it. Require user confirmation before solving. Check full legality only after all faces are assembled. Sticker counts and legality can help flag a suspect reading. They cannot establish that a legal state matches the physical cube, so never silently change colors or rotate grids to produce a legal state.
6. **Handle camera lifecycle.** On Android use CameraX’s keep-only-latest strategy and close every `ImageProxy` on every path. On iOS use a serial AVFoundation analysis queue and discard late frames. Design around a 30 FPS preview where supported. Throttle analysis independently and use higher capture rates only after profiling. Stop the camera when leaving the scan screen or when the app is backgrounded. Captured grids survive backgrounding through the draft in §5.2.

Manual entry through the face editor and notation entry use the same canonical face conventions, palette, revision tracking, and validation, with explicit controls for rotating a captured grid and editing stickers. Always allow these paths when camera permission is denied or image quality is poor.

### 7.2 Guided fixes and the unsolvable-cube assistant

**Guided fixes.** When validation fails, `suggestFixes` enumerates small candidate edits and keeps those that produce a fully legal state:

- a single sticker recolor, when exactly one color is over count and one is under,
- a swap of two sticker colors, when counts are correct but pieces or invariants fail (1,431 pairs at most),
- a 90°, 180°, or 270° rotation of one face grid.

Rank candidates by the scan confidence of the stickers involved, lowest first, and by fewest stickers changed for manual input. Show at most three, each with a before and after preview on the affected faces. Applying one is a normal user edit that creates a new revision. If there are no candidates or more than a small threshold of equally ranked ones, show the flagged areas and offer a rescan instead of a long list. The enumeration validates fewer than two thousand candidates and must complete within the UI budget in §10.

**Unsolvable-cube assistant.** Physical cubes do get twisted corners, flipped edges, and incorrect reassembly. When the user confirms that the entered state matches the cube, report the failed invariant from validation step 3 or 4 in physical terms: twist one corner by a stated direction, flip one edge, or swap two pieces. Highlight a suggested piece, explain that any piece of that type restores solvability, and re-validate after the user edits the state to match the corrected cube. Do not present this path before the user has reviewed the reading, since a misread sticker is the more common cause.

### 7.3 Kociemba two-phase solver

Use coordinate move tables and admissible pruning bounds with iterative deepening.

- **Phase 1** solves corner twist and edge flip and moves the four UD-slice edges into the UD slice in any order. The target is the subgroup G₁ generated by U, D, R2, L2, F2, and B2. Phase 1 can use all 18 outer face turns.
- **Phase 2** solves corner permutation, the permutation of the eight U/D-layer edges, and the permutation of the four slice edges. Its moves are `U U' U2 D D' D2 R2 L2 F2 B2`.
- **Solution selection** returns the first verified complete result in the default mode. An optional improvement request may try alternative phase-1 paths within a new budget while retaining the existing verified solution. Treat the requested move count as a preference. Kociemba two-phase search generally finds short solutions, and the proposed move-length target is a measured percentile.
- **Target states.** To reach a validated target `P` from a validated state `A`, solve the composed state `P⁻¹·A`, which is the current state expressed relative to the target, and apply the resulting moves from `A`. Fix the composition order with a fixture, since the convention is easy to invert. Verification replays from `A` and compares with `P` exactly.
- **Outcome semantics** distinguish `ok` (which includes zero moves when the state already equals the target), `invalid_state`, `budget_exhausted`, `cancelled`, `tables_unavailable`, and `internal_error`. If the budget expires with a verified result, return the solution. A timeout without a result is retryable. Cancellation or supersession discards the result. Check cancellation and the monotonic deadline periodically during the search.
- **Verification** replays every solution from the original immutable state with the shared move model and checks for exact equality with the solved state or the requested target. If replay fails, return an internal error and suppress playback. Use independent golden fixtures to catch errors shared by the solver and move model.

**Licensing.** Select and pin the algorithm implementation and dependency licences before writing integration code. Treat GPL-only implementations as excluded for a closed-source store binary unless legal review approves otherwise. Kociemba’s Python reference solver is GPL-licensed and serves as a specification and fixture source here, not as shipped code. The min2phase family states a dual GPLv3 and MIT licence in its README, which makes it a candidate. Confirm the licence text at the pinned commit. A clean implementation from Kociemba’s published description remains the fallback.

**Tables.** Table footprint varies by orders of magnitude between implementations, from megabyte-class symmetry-reduced tables to several hundred megabytes for robot-oriented solvers, so it is a selection criterion alongside speed. Generate move and pruning tables from pinned tooling, at build time or on device at first use if generation is fast enough on baseline devices (§12). Include a format version, coordinate schema or generator identifier, bounds, and a checksum. Verify assets before one-time initialization and share read-only tables across requests. A corrupt or missing asset must surface the recoverable error in §2.4 without crashing or requiring a network download. On-device regeneration is the preferred repair path where supported. Choose compressed versus memory-mapped packaging after measuring shipped size, extraction cost, and cold-start memory.

### 7.4 Scrambles, patterns, and timer

- **Random-state scrambles.** Sample a uniform legal state with `randomState`, solve it, and emit the inverse of the verified solution as the scramble. Verify by applying the scramble to the solved state and comparing with the sampled state. Show the scramble as notation and as a net of the expected result so users can check their cube. Describe these as random-state scrambles. Do not describe them as official competition scrambles.
- **Pattern library.** Store each pattern as a validated target state with a name and thumbnail. From a solved cube show the direct sequence. From any other valid state use target-state solving (§7.3).
- **Timer.** Hold-to-arm and release-to-start, tap anywhere to stop, optional 15-second inspection, `+2` and `DNF` penalties, and sessions. Statistics are single best, mean, ao5, and ao12, where ao5 and ao12 drop the best and worst results and average the rest, and a `DNF` counts as the worst. Use the monotonic clock. Keep the screen awake while armed or running. The running display is large, uses tabular digits, and can be hidden during a solve for users who find it distracting.

### 7.5 Beginner and CFOP guidance

Beginner and CFOP use separate stage planners over the shared move model. CFOP covers cross, four F2L pairs, OLL, and PLL. Solve F2L pairs while preserving completed work. Recognize last-layer cases with AUF (adjustment of the U face) and include final alignment. A beginner plan uses its own layer-by-layer stages, instructions, and algorithms.

Return typed moves and human-readable stage annotations. Define and test state predicates for each stage, including preservation of prerequisite stages at step boundaries and exact solved state at completion. For the initial teaching release, choose sequences expressible with outer face turns. If later lessons require wide or slice moves, define their typed representation and frame transformations before supporting them. Keep regrips distinct from logical turns and test that the on-screen arrows, text instructions, and replay agree.

- **Stage presentation.** The player shows the current stage name, its goal as a picture of the target predicate, and progress through stages. Each stage has a short “why this works” note.
- **Hint mode.** Reveal the next stage goal first, then the next move on a second request. Hints are computed from the current state, so they stay correct after the user makes their own moves on a smart cube or re-enters the state.
- **Algorithm trainer.** Each OLL and PLL case stores its recognition picture, one outer-face algorithm, and a setup sequence derived as the inverse of the algorithm. Fixtures check that the algorithm solves its case.

### 7.6 Smart cube BLE integration

Treat GAN, Giiker, GoCube, and MoYu as candidate vendor families. Publish compatibility by exact model, protocol generation, firmware range, and platform after testing. Each adapter owns discovery identifiers, GATT characteristics, message decoding, and any documented or verified vendor-specific handshake. A public GAN example alone covers multiple protocol generations, so a single UUID and fixed payload format cannot define general smart-cube support.

Normalize supported events to `Snapshot`, `Turn`, and optional `Orientation` and `Battery` events. Carry a session ID, monotonic receive timestamp, and device move counter or device timestamp when available. Convert vendor moves to the canonical cube frame. IMU orientation can drive view pose, independently of logical turns.

- Set up subscriptions and establish a baseline using a validated snapshot or an explicitly confirmed state when the adapter supports reliable tracking from that baseline. Reconcile any turns arriving around snapshot acquisition using protocol counters where available, or require the cube to stay still during a fresh baseline.
- Ignore confirmed duplicates. Apply each accepted turn once and in order. If a sequence gap, ambiguous reconnect, or inconsistent snapshot occurs, mark the state unsynchronized, pause move guidance and analytics, and obtain a fresh baseline. For protocols without reliable sequencing, verify against snapshots when possible and expose confidence limitations.
- Keep initial support foreground-only. Stop scanning and close active GATT operations on disposal. Handle Bluetooth off, permission denial, unsupported firmware, and user disconnect while preserving manual solving. Validate packet size, fields, and ranges before state updates. Benchmark connected-notification processing separately from radio and firmware latency.
- Show connection, synchronization, and battery state in one compact status element. In the player, a correct physical turn advances the step and a wrong turn shows the undo move. Pairing lists only models in the published compatibility matrix and says so.

## 8. End-to-end flow and playback

```mermaid
sequenceDiagram
    actor User
    participant App as Session controller
    participant CV as Camera or manual entry
    participant Core as Validator and solver
    participant Player as Solution player
    User->>App: Start entry
    App->>CV: Acquire oriented grids
    CV-->>App: Candidate state and confidence
    App-->>User: Review and correct
    User->>App: Confirm and solve
    App->>Core: Validate and solve input revision
    alt Verified solution for current revision
        Core-->>App: Typed moves and initial state
        App->>Player: Load verified solution
        User->>Player: Step or play
    else Validation or solver failure
        Core-->>App: Structured error and guided fixes
        App-->>User: Show recovery action
    end
```

Derive the rendered cube from the initial state plus the committed move prefix. Animate only the selected layer and commit the logical move once on completion. Cancel an interrupted animation by restoring the last committed state. Implement back and seek from deterministic snapshots or replay. Camera orbit changes the viewpoint only. Display the reference top/front colors, current move, and direction outside the renderer as text, and provide reduced-motion stepping.

**Player behavior.**

- Default to stepwise playback. Autoplay is opt-in, with a dwell between moves adjustable from 1 to 5 seconds, and it pauses when the app loses focus.
- Keep a persistent grip reminder, for example “White on top, green in front”, with color names and glyphs. Repeat it prominently after any pause longer than a set interval.
- Show the current move three ways when space allows: arrow on the cube, sentence, and notation. The move list highlights the current move and scrolls to keep it visible. The scrubber shows one tick per move and stage boundaries when a teaching method is active.
- Keep the screen awake while the player is in the foreground and release that on exit.
- Optional spoken moves use on-device speech synthesis and need no permission.
- **“My cube doesn’t match.”** Show the expected state at the current step as a net beside the 3D view so the user can compare. Offer to step back to the last matching point, or to re-enter or rescan the current physical state, which starts a new solve from there. Keep the original record.

## 9. Persistence, permissions, and future services

- **Local persistence.** Store `SolveRecord` with `id`, `createdAtUtc`, `source`, versioned initial facelets, optional target state, optional known scramble, solution moves, method, and optional physical solve duration with penalty. Record solver compute time separately from the timer and preserve the time source for analytics. A camera capture supplies a cube state even when its original scramble is unknown. Use monotonic time for durations. Store the in-progress draft and player position separately from completed records (§5.2). Optional local preferences and device records use app-local IDs and platform-managed peripheral references. Keep profile, ranking, and cloud identifiers out of the offline data model until required. Version schemas and test migrations before release.
- **User control of data.** Provide export of history as JSON and CSV, import of a previous export, and delete-all, in Settings. Treat imported files and pasted or scanned cube states as untrusted input: bound sizes, parse strictly, and pass every state through `validate`.
- **Sharing.** Share a solution as text or as an image card rendered on device. Share a cube state as its facelet string or a QR code of that string. Shared content contains no identifiers.
- **Privacy.** Camera frames and sticker samples remain in memory during scanning and are discarded afterward. Exclude image buffers, cube identifiers, and raw BLE packets from default logs or telemetry. Ship no third-party analytics or advertising SDK in the offline releases. Use the stores’ aggregated stability reporting for crash and hang rates. Request camera access only on entry to the scan flow. Use `NSCameraUsageDescription` and, when BLE is enabled, `NSBluetoothAlwaysUsageDescription` on iOS. Use runtime camera permission on Android.
- **Android BLE permissions.** For Android 12+ with a modern target SDK, request `BLUETOOTH_SCAN` and `BLUETOOTH_CONNECT` as applicable. Declare `neverForLocation` only if the app never derives location from scans and verify that supported models still appear because the flag can filter some beacons. For Android 10–11 foreground scanning, scope legacy Bluetooth permissions and the required fine-location permission to those versions, or evaluate Companion Device Manager as an alternative discovery flow.
- **Online extensions.** Define authenticated history sync over HTTPS, WebSockets for live events, and CDN delivery for media in a separate design. Specify opt-in, data export and deletion, conflict handling, retention, and leaderboard trust rules before implementation. Built-in solving, validation, and local playback remain usable after a fresh offline launch.

## 10. Performance and experience targets

These are proposed targets. Gate release against measurements on a named device matrix that includes at least one device near each platform’s minimum baseline, one recent device per platform, one tablet or foldable per platform, and one Android device or emulator image with 16 KB pages. Record OS, app build, device model, and thermal conditions.

### 10.1 Engineering targets

| Metric | Proposed target | Measurement |
| --- | --- | --- |
| Warm solve | p95 ≤ 250 ms on baseline devices; <50 ms is a stretch goal on recent devices | Validated state to verified solution, excluding UI and with initialized tables |
| Cold solve | p95 ≤ 2 s including table initialization | Fresh process, offline, using the same fixed corpus |
| Search availability | ≥99.9% of the fixed valid corpus solved within a 2 s wall-clock search budget | Count timeouts explicitly. Report latency, result rate, and HTM p50/p95. Treat 22 HTM at p95 as a stretch target |
| Validation and guided fixes | p95 ≤ 50 ms for `validate` plus `suggestFixes` on baseline devices | Corpus of invalid states derived from the legal corpus by one recolor, one swap, and one face rotation |
| Camera and analysis | 30 FPS preview where supported and ≥10 analyzed frames/s during stable framing | Log preview frames, analysis throughput and p95 latency separately at a documented resolution |
| Camera acquisition | ≥95% exact first-pass state in supported indoor conditions; p95 ≤ 60 s for completed scans | Compare all 54 stickers with ground truth before manual edits. Count aborts and timeouts in the accuracy denominator and report them separately |
| Player rendering | ≥95% of frames within the display’s frame budget during turns at 60 Hz on baseline devices. Input to first visual response ≤ 100 ms | Platform frame-timing tools during a scripted 20-move playback with orbit |
| BLE processing | p95 ≤ 20 ms notification receipt to logical state update on supported models | Host monotonic timestamps. Report end-to-end delay separately where measurable |
| App size | ≤75 MB per-device compressed download | Measure store-equivalent release artifacts for representative devices, including bundled tables. Build OpenCV with only the modules the scanner uses |
| Energy and memory | Establish baseline budgets before release | Profile a fixed-duration scan, solve, playback, and optional BLE scenario under controlled brightness and thermal state. Record peak memory and energy by mode |
| Stability | Crash and hang rates within each store’s good-standing thresholds, with a tighter internal target set after beta | Store-provided aggregated reports |
| Offline reliability | Manual entry, validation, solving, and playback pass in airplane mode after a fresh install and cold start | Run on both platforms with no cached assets from network services |

### 10.2 Experience targets

| Metric | Proposed target | Measurement |
| --- | --- | --- |
| First solve | Median ≤ 4 min from first launch to a verified solution by face editor, and ≤ 2 min by scan | Moderated sessions with at least 12 participants new to the app, own cube, no assistance |
| Guided solve completion | ≥85% of participants physically solve their cube by following the player | Same sessions. Count recoveries through “my cube doesn’t match” separately |
| Scan completion | ≥90% of started scans reach review without abandoning | Scan protocol below, plus opt-in beta counts |
| Fix success | ≥80% of single-error invalid states are resolved through a guided fix within two taps | Seeded misreads on the invalid-state corpus, then moderated check |
| Perceived usability | System Usability Scale mean ≥ 80 | Post-session questionnaire |
| Accessibility | All release-1 flows completable with VoiceOver and TalkBack, at the largest text size, with switch input, and with the glyph overlay in a color-vision simulation. No blocker findings | Scripted audit per release, plus sessions with at least three assistive-technology users |

Use the same versioned corpus across platforms. Include at least 1,000 seeded, uniformly sampled legal states and a separate set of known difficult positions, solved and near-solved cases. Sample corner and edge permutations with matching parity and orientations constrained by their sums. Measure hard fixtures separately, document the warm-up procedure, and report percentiles together with timeout counts. For scanning, freeze a protocol before testing. Cover at least 100 guided attempts across multiple users and stickered and stickerless cubes, including cubes with a center logo, and include angle, glare, shadow, and color-confusion stress cases. Preserve manual recovery paths for unsupported conditions.

## 11. Verification and release gates

| Level | Required checks |
| --- | --- |
| Shared core | Golden facelet/cubie conversions and all 18 moves against independently obtained fixtures. Inverse and four-quarter-turn identity. Random legal state round-trips. Cases with invalid counts, repeated pieces, mirrored corners, one flipped edge, one twisted corner, and a two-piece swap causing parity mismatch. Notation parser accept and reject tables. Every guided fix yields a legal state and the seeded error is among the suggestions |
| Solve | Replay every returned solution with an independent move oracle in CI. Test solved input, short inputs, hard cases, target states, cancellation, deadline, concurrent requests, stale results, and damaged or missing tables. Scramble round-trip: applying a generated scramble to solved reproduces the sampled state |
| Session | Shared conformance vectors pass on both platforms. Process-death and backgrounding restoration at every state in §5.2 |
| Camera | Fixtures with known grids for each face, correct and incorrect rotations, mirrored input, varied colors, strides, glare and blur, and center logos. Physical tests compare canonical output with ground truth, including rescans, interrupted capture, and deliberately twisted layers |
| Platform and player | Denied permissions, background/foreground transitions, orientation and window-size changes, fold and unfold, rapid edits during search, autoplay interruption, backward stepping, seeking, reduced motion, 3D renderer failure fallback to the net player, and save/migration where persistence is enabled |
| Design and content | Screenshot tests for every screen in light and dark themes, at default and largest text sizes, in compact and expanded widths. Token-generated contrast checks. Arrow, sentence, notation, and replay agree for all 18 moves. Pseudo-locale and right-to-left runs with no truncation or mirrored cube content |
| Accessibility | Automated checks with platform accessibility scanners in CI. Manual screen-reader, switch, text-size, and reduced-motion scripts per §10.2. Touch-target audit |
| Teaching, practice, and BLE | Validate every delivered stage end state and every trainer case. Timer statistics against hand-computed fixtures including penalties. Use protocol fixtures and real devices to exercise disconnects, counter wrap, gaps, duplicate and malformed packets, firmware mismatches, and snapshot/turn races |
| Packaging and compliance | Run native unit tests and sanitizers in CI. Verify table schema, checksums, and loading on store-equivalent builds. Check 16 KB alignment of every shared library and run on a 16 KB image. Validate the privacy manifest and declared permissions against actual use. Pin OpenCV, solver, renderer, and other dependencies, check their redistribution terms, and generate the in-app licence screen from the pinned set |

## 12. Decisions to validate during implementation

| Decision | Verification needed |
| --- | --- |
| Solver library and table footprint | Compare candidate versions for licence compatibility, verified replay, memory, cold/warm latency, table size, on-device generation time, and length distribution |
| Renderer integration | Prototype one move and one seek on baseline iOS and Android hardware. Verify RealityKit availability for the selected APIs on iOS 16 and Filament performance on Android 10. Confirm the 2D net fallback |
| Deployment floors | Confirm iOS 16 and Android 10 against current install-base data and the APIs each floor rules out. Each extra OS version adds test-matrix cost |
| Camera recognition | Calibrate stability, auto-capture, and color-confidence thresholds on development fixtures, then evaluate on a held-out physical scan set |
| Guided-fix presentation | Test in moderated sessions whether suggestions help or mislead, and tune the maximum number shown |
| Visual design | Validate the token set, cube render styles, and glyph set in a design review and with color-vision-deficient participants before freezing |
| Launch languages and audience | Choose launch locales and the declared audience and age rating. Confirm implications for analytics and later online features |
| Monetization | Undecided. Proposed constraint: no model may gate offline solving of the user’s own cube or interrupt playback |
| BLE support | Select the first exact model after confirming hardware access, protocol behavior and recovery, and supported firmware |
| Release sequencing and thresholds | Confirm the rollout in §1.3 and refine the provisional targets using device benchmark and usability results |

## 13. References

- Herbert Kociemba’s [two-phase overview](https://www.kociemba.org/twophase.htm), [coordinate-level algorithm](https://www.kociemba.org/math/twophase.htm), and [pruning tables](https://www.kociemba.org/math/pruning.htm).
- Kociemba’s reference [facelet indices and cubie ordering](https://github.com/hkociemba/RubiksCube-TwophaseSolver/blob/master/defs.py) and [cubie-level conventions](https://kociemba.org/math/cubielevel.htm).
- [min2phase](https://github.com/edmw/min2phase), an optimized two-phase implementation whose README states GPLv3 and MIT licences, and [rob-twophase](https://github.com/efrantar/rob-twophase), whose published table sizes illustrate the footprint range.
- World Cube Association [Article 12 face-move notation](https://www.worldcubeassociation.org/regulations/guidelines/#article-12-notation).
- Apple’s [SceneKit migration guidance](https://developer.apple.com/documentation/RealityKit/bringing-your-scenekit-projects-to-realitykit), [RealityKit non-AR mode](https://developer.apple.com/documentation/realitykit/arview/cameramode-swift.enum/nonar), [sensor permissions](https://developer.apple.com/documentation/technologyoverviews/device-sensors), and [upcoming submission requirements](https://developer.apple.com/news/upcoming-requirements/).
- Android’s [CameraX image analysis](https://developer.android.com/media/camera/camerax/analyze), [Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions), [16 KB page-size support](https://developer.android.com/guide/practices/page-sizes), [target API level requirements](https://developer.android.com/google/play/requirements/target-sdk), and [Compose Material 3 releases](https://developer.android.com/jetpack/androidx/releases/compose-material3).
- Public [GAN smart cube integration example](https://github.com/afedotov/gan-cube-sample) covering multiple protocol generations.

## Appendix A. Changes from version 1.1.0

| Area | Change | Reason |
| --- | --- | --- |
| Product experience (§2, new) | Navigation, first run, screen and state inventory, failure copy, feature catalogue | 1.1.0 specified the engine and left the user-facing product undefined |
| Design system (§3, new) | Platform expression, contrast-checked tokens, cube rendering, motion and haptics, adaptive layout, tone | A consistent and attractive result needs decisions recorded before implementation |
| Accessibility and localization (§4, new) | Color independence, screen reader, touch target, one-handed, and motion requirements as release gates | A color-matching puzzle is unusable for many people without them, and 1.1.0 covered only labels and reduced motion as test items |
| Release scope (§1.3) | Smart cubes split from teaching. Practice features added to release 3 | Hardware and protocol risk should not block teaching content |
| Manual entry (§2.3, §6) | Single-face editor with mini net. Notation entry with a defined grammar | A full net is below minimum touch-target size on phones. Notation entry serves speedcubers at low cost |
| Guided fixes (§7.2, new) | Ranked legal-state suggestions and a physical-correction assistant | Keeps the “never silently change” rule while giving users a next step |
| Scanning (§7.1) | Auto-capture with exposure and white-balance lock, torch, center-logo handling, rotation coaching | Reduces the most common scan failures and user confusion between faces |
| Solver (§7.3) | Target-state solving, explicit licence position, table footprint as a criterion, on-device regeneration as repair | Enables patterns, removes a store-distribution risk, and ties table choice to the size budget |
| Practice (§7.4, new) | Random-state scrambles, pattern library, timer with trimmed averages | Feature breadth built mostly on the existing solver and move model |
| Teaching (§7.5) | Stage presentation, hint mode, algorithm trainer | Makes the teaching release a learning tool beyond a longer move list |
| Architecture (§5) | Shared session specification with conformance vectors. Draft and player restoration. Store compliance: required SDK, privacy manifest, target API 36, 16 KB pages | Two native controllers drift without a shared spec. The compliance items block submission |
| Player (§8) | Stepwise default, grip reminder, hands-free modes, screen wake, mismatch recovery | The user’s hands are on the cube and losing track mid-solve is the main failure in use |
| Data (§9) | Export, import, delete-all, sharing, no third-party analytics in offline releases | User control and a privacy posture consistent with the offline promise |
| Targets and gates (§10, §11) | Experience targets, rendering and fix budgets, design, accessibility, session, and compliance gates | Makes usability and design quality measurable release criteria |
