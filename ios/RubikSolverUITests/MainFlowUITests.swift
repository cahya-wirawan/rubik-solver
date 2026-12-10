import XCTest

/// S1-23: the main flow end to end, as a user does it: type a scramble with the keypad,
/// review, solve, follow every move to Solved, and find the solve in History.
@MainActor
final class MainFlowUITests: XCTestCase {
    func testScrambleSolvePlayAndFindInHistory() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"]
        app.launch()

        app.buttons["solve.entry.notation"].tap()
        for move in ["R", "U", "F'", "L2", "D"] {
            let key = app.buttons["keypad.\(move)"]
            XCTAssertTrue(key.waitForExistence(timeout: 10), move)
            key.tap()
        }
        XCTAssertTrue(app.staticTexts["notation.count"].label.contains("5"), app.staticTexts["notation.count"].label)
        app.buttons["notation.done"].tap()

        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()

        let next = app.buttons["player.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        var steps = 0
        while next.exists && steps < 23 {
            next.tap()
            steps += 1
        }
        XCTAssertTrue(app.buttons["solved.new"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(steps, 0)
        XCTAssertLessThanOrEqual(steps, 22, "solutions are at most 22 moves (D-016)")
        app.buttons["solved.new"].tap()

        app.tabBars.buttons.element(boundBy: 1).tap()
        let row = app.buttons["history.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("\(steps) moves"), row.label)
    }
}
