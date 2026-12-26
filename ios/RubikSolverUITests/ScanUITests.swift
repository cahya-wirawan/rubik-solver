import XCTest

/// S3-07 and S3-08: the scan screen on simulated camera frames (`-scan-simulate`, Debug
/// builds). Each quality flag shows its prompt; clean frames go into review by auto-capture or
/// the shutter; the permission explanation comes first, and denial leads to the face editor.
@MainActor
final class ScanUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = false }

    private func openScan(_ mode: String, _ extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES", "-scan-simulate", mode] + extra
        app.launch()
        app.buttons["solve.entry.scan"].tap()
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testEveryQualityFlagShowsItsPrompt() {
        let prompts = [
            "lowLight": "Too dark. Turn on the light or find a brighter spot.",
            "glare": "A reflection hides a sticker. Tilt the cube a little.",
            "blur": "Hold still.",
            "noGrid": "Fit one face of the cube in the square.",
            "clipped": "Move back a little. The face doesn't fit in the square.",
            "tooSmall": "Move closer. The face should fill the square.",
            "skewed": "Hold the face straight towards the camera.",
        ]
        for (flag, text) in prompts.sorted(by: { $0.key < $1.key }) {
            openScan(flag)
            let prompt = any("scan.prompt.\(flag)")
            XCTAssertTrue(prompt.waitForExistence(timeout: 10), flag)
            XCTAssertEqual(prompt.label, text, flag)
            XCTAssertFalse(app.buttons["scan.capture"].isEnabled, "\(flag): a flagged frame is not captured")
        }
    }

    func testAutoCaptureTakesSixFacesIntoReview() {
        openScan("ok")
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 30))
    }

    func testManualShutterTakesSixFacesIntoReview() {
        openScan("ok", ["-scan.autoCapture", "NO"])
        XCTAssertTrue(any("scan.prompt.ready").waitForExistence(timeout: 10))
        for (step, face) in ["F", "R", "B", "L", "U", "D"].enumerated() {
            XCTAssertTrue(any("scan.coach.\(face)").waitForExistence(timeout: 5), face)
            XCTAssertEqual(app.staticTexts["scan.step"].label, "Face \(step + 1) of 6")
            let capture = app.buttons["scan.capture"]
            XCTAssertTrue(capture.waitForEnabled(timeout: 5), face)
            capture.tap()
            if face == "R" {
                // Redo the last face once: it is captured again.
                app.buttons["scan.recapture"].tap()
                XCTAssertTrue(any("scan.coach.R").waitForExistence(timeout: 5))
                XCTAssertTrue(capture.waitForEnabled(timeout: 5))
                capture.tap()
            }
        }
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
    }

    func testDeniedCameraOffersTheFaceEditor() {
        openScan("denied")
        XCTAssertTrue(app.staticTexts["Camera is off for this app"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["scan.openSettings"].exists)
        app.buttons["scan.enterColours"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
    }

    /// S3-08 "done when": the explanation comes before the system prompt, and denying there
    /// leads to the face editor.
    func testDenialAfterThePrimingLeadsToTheFaceEditor() {
        openScan("ask-deny")
        let body = "The camera pictures are analysed on this device and are never stored or sent."
        XCTAssertTrue(app.staticTexts[body].waitForExistence(timeout: 10))
        app.buttons["scan.priming.continue"].tap()
        XCTAssertTrue(app.staticTexts["Camera is off for this app"].waitForExistence(timeout: 10))
        app.buttons["scan.enterColours"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
    }

    func testGrantingAfterThePrimingStartsTheScan() {
        openScan("ask", ["-scan.autoCapture", "NO"])
        app.buttons["scan.priming.continue"].tap()
        XCTAssertTrue(any("scan.prompt.ready").waitForExistence(timeout: 10))
    }

    func testThePrimingOffersTheFaceEditorToo() {
        openScan("ask")
        app.buttons["scan.priming.enterColours"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
    }
}

private extension XCUIElement {
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
