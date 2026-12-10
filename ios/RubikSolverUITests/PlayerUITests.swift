import XCTest

/// S1-17: the 2D net player shows the move as sentence and notation, switches style, explains
/// notation, seeks with the move list, and steps to Solved. The cube is "R U F" from solved,
/// so the solution is "F' U' R'".
@MainActor
final class PlayerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES",
                               "-ui-test-draft", "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"]
        app.launch()
        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
    }

    func testSentenceNotationAndStepping() {
        let current = app.descendants(matching: .any)["player.current"]
        XCTAssertTrue(current.exists)
        XCTAssertEqual(current.label, "Turn the front face (Green) counterclockwise")
        XCTAssertEqual(current.value as? String, "F'")
        XCTAssertTrue(app.staticTexts["player.grip"].exists || app.otherElements["player.grip"].exists)

        app.buttons["player.next"].tap()
        XCTAssertEqual(current.label, "Turn the top face (White) to the right")
        XCTAssertEqual(current.value as? String, "U'")
        app.buttons["player.previous"].tap()
        XCTAssertEqual(current.value as? String, "F'")

        // The scrubber seeks.
        app.sliders["player.scrubber"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(current.value as? String, "R'")
        XCTAssertEqual(current.label, "Turn the right face (Red) down")

        app.buttons["player.next"].tap()
        XCTAssertTrue(app.buttons["solved.new"].waitForExistence(timeout: 5))
    }

    func testGlossaryListsEveryMove() {
        app.buttons["player.glossary"].tap()
        XCTAssertTrue(app.buttons["glossary.done"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["R'"].exists || app.cells.containing(.staticText, identifier: "R'").count > 0)
        app.buttons["glossary.done"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 5))
    }
}
