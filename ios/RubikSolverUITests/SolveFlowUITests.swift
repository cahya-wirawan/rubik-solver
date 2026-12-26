import XCTest

/// S1-12: a new install reaches the demo player in two taps (here: one), steps through the
/// whole solution to the solved screen, and returns home.
@MainActor
final class SolveFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store"]
        app.launch()
    }

    func testDemoReachesThePlayerAndSolves() {
        let demo = app.buttons["solve.demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 10))
        demo.tap()  // tap 1 of at most 2

        let next = app.buttons["player.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "demo player reached in one tap")
        XCTAssertTrue(app.staticTexts["player.progress"].exists)

        var taps = 0
        while next.exists && taps < 30 {
            next.tap()
            taps += 1
        }
        XCTAssertTrue(app.staticTexts["Solved!"].waitForExistence(timeout: 10))
        XCTAssertGreaterThan(taps, 5)
        // The finished cube is shown too, in 3D or as the net.
        let cube = app.descendants(matching: .any)
        XCTAssertTrue(cube["player.cube3d"].exists || cube["player.net"].exists, "the solved cube is shown")
        app.buttons["solved.new"].tap()
        XCTAssertTrue(app.buttons["solve.demo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Recent solves"].waitForExistence(timeout: 5), "the solve was saved")
    }

    func testClosingThePlayerReturnsHome() {
        app.buttons["solve.demo"].tap()
        XCTAssertTrue(app.buttons["player.close"].waitForExistence(timeout: 20))
        app.buttons["player.close"].tap()
        XCTAssertTrue(app.buttons["solve.demo"].waitForExistence(timeout: 10))
    }
}
