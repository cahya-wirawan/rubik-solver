import XCTest

/// S2-05: hands-free playback (TDD §8). Autoplay advances by itself and pauses when the app
/// loses focus; tap anywhere goes to the next move when switched on in Settings.
@MainActor
final class HandsFreeUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"] + extra
        app.launch()
        return app
    }

    private func openPlayer(_ app: XCUIApplication) {
        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()
        XCTAssertTrue(app.buttons["player.play"].waitForExistence(timeout: 10))
    }

    func testAutoplayPlaysToTheEnd() {
        let app = launch(["-ui-test-draft", cube])
        openPlayer(app)
        app.buttons["player.play"].tap()
        // Three moves at the default 2 s pause plus the turns.
        XCTAssertTrue(app.buttons["solved.new"].waitForExistence(timeout: 20))
    }

    func testAutoplayPausesWhenTheAppLosesFocus() {
        let app = launch(["-ui-test-draft", cube])
        openPlayer(app)
        let progress = app.staticTexts["player.progress"]
        app.buttons["player.play"].tap()
        XCUIDevice.shared.press(.home)
        sleep(6)  // longer than two autoplay steps: unpaused, the three moves would be done
        app.activate()
        XCTAssertTrue(app.buttons["player.play"].waitForExistence(timeout: 10),
                      "autoplay kept going in the background")
        // A slow runner can take one step before Home is pressed; more means it kept going.
        XCTAssertLessThanOrEqual(step(progress.label), 1, "autoplay kept going in the background")
        let back = progress.label
        sleep(4)  // and it stays paused after coming back
        XCTAssertEqual(progress.label, back)
        XCTAssertEqual(app.buttons["player.play"].label, "Play")
    }

    /// 0 at the start, n - 1 for "Move n of 3".
    private func step(_ label: String) -> Int {
        let parts = label.split(separator: " ")
        guard parts.first == "Move", parts.count > 1, let n = Int(parts[1]) else { return 0 }
        return n - 1
    }

    func testTapAnywhereAdvances() {
        let app = launch([])
        app.buttons["settings.open"].firstMatch.tap()
        let toggle = app.switches["settings.tapanywhere"]
        for _ in 0..<6 where !(toggle.exists && toggle.isHittable) { app.swipeUp() }
        for _ in 0..<3 where (toggle.value as? String) != "1" {
            toggle.switches.firstMatch.tap()
            let changed = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)
            _ = XCTWaiter.wait(for: [changed], timeout: 3)
        }
        XCTAssertEqual(toggle.value as? String, "1")
        app.buttons["settings.done"].tap()
        let demo = app.buttons["solve.demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 10))
        for _ in 0..<4 where !demo.isHittable { app.swipeUp() }
        demo.tap()  // the demo opens the player directly
        XCTAssertTrue(app.buttons["player.play"].waitForExistence(timeout: 10))
        let progress = app.staticTexts["player.progress"]
        let before = progress.label
        progress.tap()
        let moved = expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed, progress.label)
    }
}
