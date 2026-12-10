import XCTest

/// S1-13: every sticker can be entered with the face editor, and its touch targets meet the
/// 44 pt minimum (TDD §4).
@MainActor
final class FaceEditorUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"]
        app.launch()
    }

    /// Enters the solved cube: for each face, its own colour on its eight editable stickers.
    func testAllStickersAreEnterableAndTheCubeValidates() {
        app.buttons["solve.entry.editor"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["editor.done"].isEnabled)

        for (face, offset) in zip(["U", "R", "F", "D", "L", "B"], stride(from: 0, to: 54, by: 9)) {
            // Select the face; on a slow CI simulator the first tap can land before the
            // navigator is ready, so tap again until the face's stickers show.
            let first = app.buttons["editor.sticker.\(offset)"]
            for _ in 0..<3 where !first.exists {
                app.buttons["net.face.\(face)"].tap()
                _ = first.waitForExistence(timeout: 5)
            }
            app.buttons["editor.palette.\(face)"].tap()
            for i in 0..<9 where i != 4 {
                let sticker = app.buttons["editor.sticker.\(offset + i)"]
                XCTAssertTrue(sticker.waitForExistence(timeout: 10), "sticker \(offset + i)")
                XCTAssertGreaterThanOrEqual(sticker.frame.width, 44)
                XCTAssertGreaterThanOrEqual(sticker.frame.height, 44)
                sticker.tap()
            }
        }
        for face in ["U", "R", "F", "D", "L", "B"] {
            let chip = app.buttons["editor.palette.\(face)"]
            XCTAssertGreaterThanOrEqual(chip.frame.height, 44)
            XCTAssertTrue(chip.label.contains("9 of 9"), chip.label)
        }
        let done = app.buttons["editor.done"]
        XCTAssertTrue(done.isEnabled)
        done.tap()
        XCTAssertFalse(app.buttons["editor.done"].waitForExistence(timeout: 3))
    }

    func testTooManyOfAColourIsFlaggedOnItsChip() {
        app.buttons["solve.entry.editor"].tap()
        app.buttons["editor.palette.U"].tap()
        for face in ["F", "R"] {
            app.buttons["net.face.\(face)"].tap()
            let offset = face == "F" ? 18 : 9
            for i in 0..<9 where i != 4 { app.buttons["editor.sticker.\(offset + i)"].tap() }
        }
        // White centre + 16 stickers = 17 > 9.
        XCTAssertTrue(app.buttons["editor.palette.U"].value as? String == "Too many")
    }

    func testClosingKeepsTheDraftForResume() {
        app.buttons["solve.entry.editor"].tap()
        app.buttons["editor.sticker.18"].tap()
        app.buttons["editor.close"].tap()
        XCTAssertTrue(app.buttons["solve.resume"].waitForExistence(timeout: 5))
        app.buttons["solve.resume"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 5))
    }

    func testCoachShowsOnFirstEntryAndCanBeSkipped() {
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "NO"]
        app.launch()
        app.buttons["solve.entry.editor"].tap()
        XCTAssertTrue(app.buttons["coach.next"].waitForExistence(timeout: 5))
        app.buttons["coach.next"].tap()
        app.buttons["coach.skip"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 5))
    }
}
