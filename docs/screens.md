# Release 1 screens and their states

S1-22 asks that every release 1.0 screen has its empty and failure states drawn; M2 screens are added as they arrive. Each state
in this table is reached and captured, in light and dark, by
`ios/RubikSolverUITests/ScreenStatesUITests.swift`. The screenshots are attached to the test
results in CI. `make store-screenshots` writes them as PNG files from a 6.9-inch simulator,
for App Store Connect.

| Screen (TDD §2.3) | Normal | Empty | Failure / other states | Captures |
|---|---|---|---|---|
| Solve home | entry actions, demo | first run: no draft, no history | storage unavailable banner; resume card for a draft | 01, 02, 05 |
| Entry coach | three steps, glyph switch | — | — | 03 |
| Scan (S3-07, S3-08, simulated frames) | live overlay with glyphs, coach, net filling | first face; permission explanation before the system prompt | a quality prompt (one per flag in `ScanUITests`); a wrong centre colour (D-021); camera off with the face editor and Open settings | 27, 28, 29, 30 |
| Face editor | palette counts, mini net | blank cube (48 unset stickers) | "Too many" on a palette chip (`FaceEditorUITests`) | 04 |
| Notation entry | live preview, keypad | empty text | rejected token underlined with its reason | 06, 07 |
| Review | valid: Solve | — | count, piece, unsolvable, solver timeout, tables, internal (TDD §2.4); guided-fix suggestions (TDD §7.2); a scanned cube with uncertain stickers marked (S3-09) | 08–14, 24, 31 |
| Unsolvable-cube assistant | physical corrections, highlighted pieces | — | — | 25 |
| Solving | progress on the cube | — | "Still working" after 1 s | 15 |
| Player | 3D cube (S2-01), move as arrow, sentence, notation | — | hidden faces shown; flat net when 3D is off or not smooth | 16, 17 (glossary), 26 |
| Solved | finished cube (3D or net), saved confirmation, Share | — | not saved (storage unavailable) | 18, 23 |
| History | list | empty: on-device note and demo | — | 19, 22 |
| Replay | stepping | — | finished | 20 |
| Settings | theme, cube, data | — | delete-all disabled without storage | 21 |

Debug launch arguments used to reach states are listed in `CLAUDE.md`
(`-ui-test-draft`, `-solver-fault`, `-solver-delay-ms`, `-ui-test-store`,
`-ui-test-store-fail`).

The app icon is drawn from the tokens by `scripts/make_app_icon.swift` (`make app-icon`).
Whether a generic 3×3 cube may appear in the icon and store listing is part of the
trademark question that is still open for the app name.
