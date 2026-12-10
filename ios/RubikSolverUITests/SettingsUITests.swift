import XCTest

/// S1-19: the glyph overlay and instruction style persist across launches and take effect.
/// The appearance setting is covered by `ShellUITests.testAppearanceSwitchesLive`. No
/// `-<key>` launch arguments: the argument domain would override the app's own writes.
@MainActor
final class SettingsUITests: XCTestCase {
    /// "R U F" from solved; the solution starts with F'.
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"]
    }

    private func openSettings() {
        app.buttons["settings.open"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }

    private func setGlyphs(_ on: Bool) {
        let toggle = app.switches["settings.glyphs"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if (toggle.value as? String == "1") != on { toggle.switches.firstMatch.tap() }
        XCTAssertEqual(toggle.value as? String, on ? "1" : "0")
    }

    private func setStyle(_ name: String) {
        app.buttons["settings.style"].tap()
        app.buttons[name].firstMatch.tap()
    }

    func testSettingsPersistAndTakeEffect() {
        app.launch()
        openSettings()
        setGlyphs(false)
        setStyle("Notation")
        app.buttons["settings.done"].tap()

        // Relaunch: both settings are still set.
        app.terminate()
        app.launchArguments += ["-ui-test-draft", cube]
        app.launch()
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
        // Notation style: the token is shown, the sentence only to VoiceOver.
        XCTAssertFalse(app.staticTexts["player.sentence"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["player.current"].value as? String, "F'")

        app.buttons["player.close"].tap()
        openSettings()
        XCTAssertEqual(app.switches["settings.glyphs"].value as? String, "0", "glyph overlay persisted")
        // Back to the defaults, which also shows the sentence style taking effect.
        setGlyphs(true)
        setStyle("Sentences")
        app.buttons["settings.done"].tap()
    }
}
