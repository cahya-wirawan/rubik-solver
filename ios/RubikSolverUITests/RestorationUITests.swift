import XCTest

/// S1-21: after backgrounding and process death the app returns to the same screen and draft
/// (TDD §5.2). Uses a Debug on-disk store (`-ui-test-store`) that survives relaunches.
@MainActor
final class RestorationUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-coach.entry.seen", "YES",
                               "-ui-test-store", "RestorationUITests"] + extra
        app.launch()
        return app
    }

    override func setUp() async throws { continueAfterFailure = false }

    func testReviewIsRestoredAfterBackgroundingAndProcessDeath() {
        var app = launch(["-ui-test-reset-store", "-ui-test-draft", cube])
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.terminate()

        app = launch([])
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10), "back on review")
        XCTAssertTrue(app.descendants(matching: .any)["review.valid"].exists, "validated again")
    }

    func testPlayerPositionIsRestoredAfterProcessDeath() {
        var app = launch(["-ui-test-reset-store", "-ui-test-draft", cube])
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
        app.buttons["player.next"].tap()
        // Killed without backgrounding: the committed move was already stored.
        app.terminate()

        app = launch([])
        let current = app.descendants(matching: .any)["player.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 10), "back in the player")
        XCTAssertEqual(current.value as? String, "U'", "at the second move")
    }

    func testSolvingRestartsAfterRelaunch() {
        var app = launch(["-ui-test-reset-store", "-ui-test-draft", cube, "-solver-fault", "ok",
                          "-solver-delay-ms", "60000"])
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["solving.cancel"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.terminate()

        // The restored request runs again, this time with the real solver.
        app = launch([])
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 15), "solve restarted and finished")
        XCTAssertEqual(app.descendants(matching: .any)["player.current"].value as? String, "F'")
    }
}
