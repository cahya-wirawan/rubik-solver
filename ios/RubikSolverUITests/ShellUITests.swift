import XCTest

/// S1-09: navigation between the release-1 destinations, Settings from both headers, and a
/// live appearance switch.
@MainActor
final class ShellUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // English UI. Not "-theme": the argument domain would override the app's own writes.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store"]
        app.launch()
    }

    func testTabsSwitchBetweenSolveAndHistory() {
        XCTAssertTrue(app.navigationBars["Solve"].waitForExistence(timeout: 5))
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No solves yet"].exists)
        app.tabBars.buttons["Solve"].tap()
        XCTAssertTrue(app.navigationBars["Solve"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.tabBars.buttons.count, 2, "release 1 shows exactly Solve and History")
    }

    func testSettingsOpensFromBothHeaders() {
        for tab in ["Solve", "History"] {
            app.tabBars.buttons[tab].tap()
            app.buttons["settings.open"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), tab)
            app.buttons["settings.done"].tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 10), tab)
        }
    }

    func testAppearanceSwitchesLive() {
        app.buttons["settings.open"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))

        app.buttons["Light"].tap()
        XCTAssertGreaterThan(backgroundLuminance(), 0.7, "light appearance after choosing Light")
        app.buttons["Dark"].tap()
        XCTAssertLessThan(backgroundLuminance(), 0.3, "dark appearance after choosing Dark")
        app.buttons["Light"].tap()
        XCTAssertGreaterThan(backgroundLuminance(), 0.7, "back to light without relaunching")

        // Automatic follows the simulator's own appearance, whichever that is: it must match
        // one of the two forced appearances, not stay stuck on the last one.
        app.buttons["Dark"].tap()
        let dark = backgroundLuminance()
        app.buttons["Automatic"].tap()
        let automatic = backgroundLuminance()
        app.buttons["Light"].tap()
        let light = backgroundLuminance()
        XCTAssertTrue(abs(automatic - dark) < 0.05 || abs(automatic - light) < 0.05)

        // The choice persists across launches.
        app.buttons["Dark"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Solve"].waitForExistence(timeout: 5))
        XCTAssertLessThan(backgroundLuminance(), 0.3, "Dark persisted after relaunch")

        // Leave the simulator as we found it.
        app.buttons["settings.open"].firstMatch.tap()
        app.buttons["Automatic"].tap()
    }

    /// Mean luminance of a strip near the bottom of the screen, above the tab bar or the
    /// sheet's lower edge: plain background in every screen this test visits.
    private func backgroundLuminance() -> Double {
        // Let the appearance transition finish.
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let image = XCUIScreen.main.screenshot().image
        guard let cg = image.cgImage else { return -1 }
        let width = cg.width, height = cg.height
        let y = Int(Double(height) * 0.80)
        let context = CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: -(height - 1 - y), width: width, height: height))
        let data = context.data!.bindMemory(to: UInt8.self, capacity: width * 4)
        var total = 0.0
        for x in stride(from: width / 10, to: width * 9 / 10, by: 4) {
            let r = Double(data[x * 4]), g = Double(data[x * 4 + 1]), b = Double(data[x * 4 + 2])
            total += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
        }
        return total / Double((width * 8 / 10) / 4)
    }
}
