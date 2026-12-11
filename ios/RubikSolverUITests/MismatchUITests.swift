import XCTest

/// S2-08: "My cube doesn't match" (TDD §8). Stepping back or re-entering starts a correct new
/// solve.
@MainActor
final class MismatchUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES", "-ui-test-draft", cube]
        app.launch()
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
    }

    private func openMismatch() {
        let button = app.buttons["player.mismatch"]
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
        XCTAssertTrue(app.buttons["mismatch.reenter"].waitForExistence(timeout: 5))
    }

    func testSteppingBackComparesTheEarlierState() {
        app.buttons["player.next"].tap()
        app.buttons["player.next"].tap()
        openMismatch()
        XCTAssertEqual(app.staticTexts["mismatch.progress"].label, "Move 3 of 3")
        app.buttons["mismatch.back"].tap()
        XCTAssertTrue(app.staticTexts["mismatch.progress"].wait(for: \.label, toEqual: "Move 2 of 3", timeout: 5))
        app.buttons["mismatch.matches"].tap()
        XCTAssertEqual(app.staticTexts["player.progress"].label, "Move 2 of 3")
    }

    func testReenteringStartsANewSolveFromTheCubeAsItIs() {
        app.buttons["player.next"].tap()  // F' done; the expected cube is "R U" from solved
        openMismatch()
        app.buttons["mismatch.reenter"].tap()
        let done = app.buttons["editor.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "the editor opens with the expected state")
        done.tap()
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
        app.buttons["player.next"].tap()
        // A new solve of the remaining two moves, not the old three.
        XCTAssertTrue(app.staticTexts["player.progress"].wait(for: \.label, toEqual: "Move 2 of 2", timeout: 5),
                      app.staticTexts["player.progress"].label)
    }
}
