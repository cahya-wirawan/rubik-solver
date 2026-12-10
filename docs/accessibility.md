# Accessibility baseline (release 1)

TDD §4 asks for VoiceOver labels and order, Dynamic Type, a glyph overlay, Reduce Motion
and 44 pt targets. This page lists what is checked automatically, what the audit skips and
why, and what is left for the manual pass (S1-24).

## Automated (S1-20)

`ios/RubikSolverUITests/AccessibilityUITests.swift` runs XCTest's accessibility audit on
every release 1 screen. It runs twice, at the default text size and at the largest
accessibility size (`AccessibilityXXXL`). The screens are: home, face editor, notation
entry, review (valid and with a failure), solving, player, glossary, solved, History,
replay and Settings.

Any audit issue fails the test, except these:

| Skipped | Why | Covered instead by |
|---|---|---|
| Contrast | The audit measures pixels. It flags disabled controls (exempt under WCAG 1.4.3) and accent-on-tint buttons that measure about 5:1, and it times out on CI runners, so it isn't run. | The token contrast rules in `spec/tokens/tokens.json`, enforced by `make tokens-check`, plus the manual check in S1-24 |
| Dynamic Type on navigation bar buttons | System bar buttons don't grow with text size. iOS shows them in the Large Content Viewer. | System behaviour |
| Uninspectable element on notation entry | The system `PasteButton` is drawn out of process. | System label |

Other automated checks:

- Colour is never the only channel. Stickers carry glyphs (on by default), and palette chips,
  the grip reminder and the review messages name colours. `GlyphOverlay` is unit-tested.
- Reduce Motion: the solving pulse, the orbiting cube and the solved celebration are
  static.
- The player announces each move sentence when the step changes. The scrubber can be
  adjusted with VoiceOver.

## Manual (S1-24)

- Complete the whole flow with VoiceOver on a device: enter colours, review, solve, play to
  the end, open History and replay.
- Check the editor's row and column order with VoiceOver, and use switch control on the
  keypad and the player.
- Check the glyph overlay with a colour-vision simulation (Accessibility Inspector).
- Run Accessibility Inspector's contrast audit in both themes.
