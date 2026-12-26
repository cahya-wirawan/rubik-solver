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

    /// D-021: blue shown where green belongs waits with a prompt; the shutter keeps it, and
    /// the scan then runs on by itself (the check is off for a cube with other colours).
    func testAWrongCentreWaitsUntilTheShutterKeepsIt() {
        let swappedFB = "UUUUUUUUURRRRRRRRRBBBBBBBBBDDDDDDDDDLLLLLLLLLFFFFFFFFF"
        openScan("ok", ["-scan-simulate-facelets", swappedFB])
        let prompt = any("scan.prompt.wrongCentre")
        XCTAssertTrue(prompt.waitForExistence(timeout: 10))
        XCTAssertEqual(prompt.label, "This face has the Blue centre, not Green. Turn to the right face, "
                       + "or use the shutter if your cube has other colours.")
        // Auto-capture waits: still the first face after a few seconds of steady frames.
        sleep(3)
        XCTAssertEqual(app.staticTexts["scan.step"].label, "Face 1 of 6")
        let capture = app.buttons["scan.capture"]
        XCTAssertTrue(capture.waitForEnabled(timeout: 5))
        capture.tap()
        XCTAssertTrue(any("review.net").waitForExistence(timeout: 30), "the other faces are taken by auto-capture")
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

/// S3-09: review of a scanned cube. A rescan replaces one face and keeps the rest; stickers
/// the scan could not decide are marked; captured faces survive the app being closed.
@MainActor
final class ScanReviewUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ extra: [String]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-coach.entry.seen", "YES"] + extra
        app.launch()
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The "done when" of S3-09.
    func testARescanReplacesOneFaceAndKeepsTheRest() {
        // The retake shows R with its top row green; everything else as scanned.
        let retake = "UUUUUUUUUFFFRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
        launch(["-in-memory-store", "-scan-simulate", "ok", "-scan-simulate-retake", retake])
        app.buttons["solve.entry.scan"].tap()
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 30))
        let before = (0..<6).map { app.buttons["net.face." + String(Array("URFDLB")[$0])].label }
        XCTAssertTrue(before[1].contains("Red, Red, Red"), before[1])

        app.buttons["net.face.R"].tap()
        app.buttons["Rescan this face"].firstMatch.tap()
        // Auto-capture takes the new R at once; review opens again with only R changed.
        let changed = NSPredicate(format: "label CONTAINS %@", "Green, Green, Green, Red")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: app.buttons["net.face.R"])],
                                        timeout: 30), .completed, app.buttons["net.face.R"].label)
        let after = (0..<6).map { app.buttons["net.face." + String(Array("URFDLB")[$0])].label }
        XCTAssertTrue(after[1].hasPrefix(before[1].components(separatedBy: ":")[0]), after[1])
        XCTAssertTrue(after[1].contains("Green, Green, Green, Red"), after[1])
        for k in [0, 2, 3, 4, 5] { XCTAssertEqual(after[k], before[k], "face \(k) kept") }
    }

    func testUncertainStickersAreMarkedInReview() {
        // F's top-left sticker is grey: no cube colour, so the scan leaves it unresolved.
        let cube = "UUUUUUUUURRRRRRRRR?FFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
        launch(["-in-memory-store", "-scan-simulate", "ok", "-scan-simulate-facelets", cube])
        app.buttons["solve.entry.scan"].tap()
        XCTAssertTrue(any("review.uncertain").waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["net.face.F"].label.contains("1 uncertain"), app.buttons["net.face.F"].label)
    }

    func testCapturedFacesSurviveTheAppBeingClosed() {
        let store = ["-ui-test-store", "ScanReviewUITests", "-scan-simulate", "ok", "-scan.autoCapture", "NO"]
        launch(store + ["-ui-test-reset-store"])
        app.buttons["solve.entry.scan"].tap()
        for face in ["F", "R", "B"] {
            XCTAssertTrue(any("scan.coach.\(face)").waitForExistence(timeout: 10), face)
            let capture = app.buttons["scan.capture"]
            XCTAssertTrue(capture.waitForEnabled(timeout: 5))
            capture.tap()
        }
        XCTAssertTrue(any("scan.coach.L").waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.terminate()

        launch(store)
        XCTAssertTrue(any("scan.coach.L").waitForExistence(timeout: 10), "back at the fourth face")
        XCTAssertEqual(app.staticTexts["scan.step"].label, "Face 4 of 6")
    }
}

private extension XCUIElement {
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
