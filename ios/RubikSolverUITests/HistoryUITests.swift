import XCTest

/// S1-18: a saved solve replays after an app restart, and Settings › Delete all data empties
/// History. Uses a Debug on-disk store (`-ui-test-store`) that survives relaunches.
@MainActor
final class HistoryUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-coach.entry.seen", "YES",
                               "-ui-test-store", "HistoryUITests"] + extra
        app.launch()
        return app
    }

    func testSavedSolveReplaysAfterRestart() {
        continueAfterFailure = false
        var app = launch(["-ui-test-reset-store", "-ui-test-draft", cube])
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        app.buttons["review.solve"].tap()
        let next = app.buttons["player.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for _ in 0..<3 { next.tap() }
        XCTAssertTrue(app.buttons["solved.new"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["solved.saved"].exists || app.otherElements["solved.saved"].exists
                      || app.descendants(matching: .any)["solved.saved"].exists)
        app.buttons["solved.new"].tap()
        app.terminate()

        app = launch([])
        app.tabBars.buttons.element(boundBy: 1).tap()
        let row = app.buttons["history.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the solve is in History after a restart")
        XCTAssertTrue(row.label.contains("3 moves"), row.label)
        row.tap()

        let current = app.descendants(matching: .any)["player.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.value as? String, "F'")
        for _ in 0..<3 { app.buttons["player.next"].tap() }
        XCTAssertTrue(app.descendants(matching: .any)["replay.finished"].waitForExistence(timeout: 5))
    }

    func testDeleteAllEmptiesHistory() {
        continueAfterFailure = false
        let app = launch(["-ui-test-reset-store", "-ui-test-draft", cube])
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        app.buttons["review.solve"].tap()
        let next = app.buttons["player.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for _ in 0..<3 { next.tap() }
        app.buttons["solved.new"].tap()

        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["history.row"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["settings.open"].tap()
        let deleteAll = app.buttons["settings.deleteall"]
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for _ in 0..<6 where !(deleteAll.exists && deleteAll.isHittable) { app.swipeUp() }
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 5))
        deleteAll.tap()
        let confirm = app.buttons["settings.deleteall.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        app.buttons["settings.done"].tap()
        XCTAssertTrue(app.buttons["history.demo"].waitForExistence(timeout: 5), "History is empty again")
    }
}
