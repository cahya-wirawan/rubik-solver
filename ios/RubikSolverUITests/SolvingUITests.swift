import XCTest

/// S1-16: the solving screen says "Still working" after a second, and Cancel returns to review
/// with Solve available again. A Debug solver (`-solver-fault ok -solver-delay-ms`) stands in
/// for a slow search.
@MainActor
final class SolvingUITests: XCTestCase {
    private let scrambled = "DRLUUBFBRBLURRLRUBLRDDFDLFUFUFFDBRDUBRUFLLFDDBFLUBLRBD"

    func testStillWorkingThenCancel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES", "-ui-test-draft", scrambled,
                               "-solver-fault", "ok", "-solver-delay-ms", "60000"]
        app.launch()
        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()

        let cancel = app.buttons["solving.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["solving.still"].waitForExistence(timeout: 5))
        cancel.tap()

        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["failure.title"].exists, "cancel is not a failure")
    }
}
