import XCTest

/// S1-14: notation entry marks a malformed token with its reason, the keypad edits the text,
/// and a valid scramble goes on to review.
@MainActor
final class NotationEntryUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"]
        app.launch()
        app.buttons["solve.entry.notation"].tap()
        XCTAssertTrue(app.buttons["notation.done"].waitForExistence(timeout: 10))
    }

    func testMalformedTokenIsMarkedWithAReason() {
        let field = app.textViews["notation.field"].exists ? app.textViews["notation.field"] : app.textFields["notation.field"]
        field.tap()
        field.typeText("R U Rw F")
        let reason = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "wide move")).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertTrue(reason.label.contains("“Rw”"), reason.label)
        XCTAssertFalse(app.buttons["notation.done"].isEnabled)
        XCTAssertTrue(app.staticTexts["2 moves"].exists, "the count stops at the valid prefix")
    }

    func testKeypadBuildsAValidScrambleThatGoesToReview() {
        app.buttons["keypad.R"].tap()
        app.buttons["keypad.U'"].tap()
        app.buttons["keypad.F2"].tap()
        XCTAssertTrue(app.staticTexts["3 moves"].waitForExistence(timeout: 5))
        app.buttons["keypad.delete"].tap()
        XCTAssertTrue(app.staticTexts["2 moves"].waitForExistence(timeout: 5))
        let done = app.buttons["notation.done"]
        XCTAssertTrue(done.isEnabled)
        done.tap()
        XCTAssertFalse(app.buttons["notation.done"].waitForExistence(timeout: 3))
    }
}
