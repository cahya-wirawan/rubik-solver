import XCTest

/// S1-22 and S1-23: every release 1 screen with its empty and failure states, in both themes.
/// Each state is reached, checked by a key element, and captured as a screenshot attached to
/// the test result. With `TEST_RUNNER_SCREENSHOTS_DIR=/path` (xcodebuild passes TEST_RUNNER_*
/// to the runner) the PNGs are also written there; `scripts/store_screenshots.sh` uses that.
/// `-theme` forces the appearance for the capture only; the setting itself is tested in
/// `ShellUITests`.
@MainActor
final class ScreenStatesUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"
    private var theme = "light"
    private var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ extra: [String], coachSeen: Bool = true) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-theme", theme, "-coach.entry.seen", coachSeen ? "YES" : "NO"] + extra
        app.launch()
    }

    private func capture(_ name: String, waitingFor element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(name): \(element)")
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "\(theme)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOTS_DIR"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(theme)-\(name).png"))
        }
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func walk() {
        // Solve home: first run (no draft, no history) and storage unavailable.
        launch([])
        capture("01-home", waitingFor: app.buttons["solve.entry.editor"])
        launch(["-ui-test-store-fail"])
        capture("02-home-storage-failure", waitingFor: any("home.storage"))

        // Entry: coach, empty editor, empty and rejected notation.
        launch([], coachSeen: false)
        app.buttons["solve.entry.editor"].tap()
        capture("03-coach", waitingFor: app.buttons["coach.next"])
        app.buttons["coach.skip"].tap()
        capture("04-editor-empty", waitingFor: app.buttons["editor.done"])
        // On a slow CI runner the first tap can be lost; tap again if home doesn't show.
        for _ in 0..<2 where !app.buttons["solve.resume"].waitForExistence(timeout: 1) {
            if app.buttons["editor.close"].exists { app.buttons["editor.close"].tap() }
            _ = app.buttons["solve.resume"].waitForExistence(timeout: 10)
        }
        capture("05-home-resume", waitingFor: app.buttons["solve.resume"])
        // Relaunch: the "-coach.entry.seen NO" argument would bring the coach back here.
        launch([])
        app.buttons["solve.entry.notation"].tap()
        capture("06-notation-empty", waitingFor: app.buttons["notation.done"])
        let field = app.textFields["notation.field"].exists ? app.textFields["notation.field"] : app.textViews["notation.field"]
        field.tap()
        field.typeText("R U Rw")
        capture("07-notation-rejected", waitingFor: any("notation.reason"))

        // Review: valid and each release 1 failure row.
        launch(["-ui-test-draft", cube])
        capture("08-review-valid", waitingFor: app.buttons["review.solve"])
        let rows = [("09-review-count", "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"),
                    ("10-review-piece", "UUUUUUUUUFRRRRRRRRFFRFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"),
                    ("11-review-unsolvable", "UUUUURUUURURRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB")]
        for (name, facelets) in rows {
            launch(["-ui-test-draft", facelets])
            capture(name, waitingFor: app.staticTexts["failure.title"])
        }
        for (name, outcome) in [("12-review-budget", "budget_exhausted"), ("13-review-tables", "tables_unavailable"),
                                ("14-review-internal", "internal_error")] {
            launch(["-ui-test-draft", cube, "-solver-fault", outcome])
            app.buttons["review.solve"].tap()
            capture(name, waitingFor: app.staticTexts["failure.title"])
        }

        // Solving, player, glossary, solved (saved and not saved).
        launch(["-ui-test-draft", cube, "-solver-fault", "ok", "-solver-delay-ms", "60000"])
        app.buttons["review.solve"].tap()
        capture("15-solving-still-working", waitingFor: app.staticTexts["solving.still"])
        launch(["-ui-test-draft", cube])
        app.buttons["review.solve"].tap()
        capture("16-player", waitingFor: app.buttons["player.next"])
        if app.buttons["cube3d.hidden"].exists {
            app.buttons["cube3d.hidden"].tap()
            sleep(1)  // the view turns in 0.35 s
            capture("26-player-hidden-faces", waitingFor: app.buttons["cube3d.hidden"])
            app.buttons["cube3d.hidden"].tap()
        }
        app.buttons["player.glossary"].tap()
        capture("17-glossary", waitingFor: app.buttons["glossary.done"])
        app.buttons["glossary.done"].tap()
        for _ in 0..<3 { app.buttons["player.next"].tap() }
        capture("18-solved", waitingFor: app.buttons["solved.new"])
        app.buttons["solved.new"].tap()

        // History with a record, replay at the end, Settings.
        app.tabBars.buttons.element(boundBy: 1).tap()
        capture("19-history", waitingFor: app.buttons["history.row"].firstMatch)
        app.buttons["history.row"].firstMatch.tap()
        for _ in 0..<3 { app.buttons["player.next"].tap() }
        capture("20-replay-finished", waitingFor: any("replay.finished"))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settings.open"].firstMatch.tap()
        capture("21-settings", waitingFor: app.buttons["settings.done"])

        // Guided fixes and the unsolvable-cube assistant (S2-04).
        launch(["-ui-test-draft", "LLUFURRRBDDLRRBUUFUBRLFUBLFLURDDBLUDFDBFLFUBDRDDLBRRFB"])
        let apply = app.buttons.matching(identifier: "fix.apply").firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        for _ in 0..<6 where !apply.isHittable { app.swipeUp() }
        capture("24-review-guided-fix", waitingFor: apply)
        launch(["-ui-test-draft", "UUUUURUUURURRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"])
        let really = app.buttons["failure.secondary"]
        XCTAssertTrue(really.waitForExistence(timeout: 10))
        for _ in 0..<6 where !really.isHittable { app.swipeUp() }
        really.tap()
        capture("25-unsolvable-assistant", waitingFor: app.buttons["assist.done"])

        // Empty History, and Solved when storage is unavailable.
        launch([])
        app.tabBars.buttons.element(boundBy: 1).tap()
        capture("22-history-empty", waitingFor: app.buttons["history.demo"])
        launch(["-ui-test-store-fail", "-ui-test-draft", cube])
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
        for _ in 0..<3 { app.buttons["player.next"].tap() }
        capture("23-solved-not-saved", waitingFor: app.buttons["solved.new"])
        XCTAssertTrue(any("solved.saved").label.contains("Not saved"), any("solved.saved").label)

        // Scan (S3-07) on simulated frames: a prompt, a face captured into the net, camera off.
        launch(["-scan-simulate", "glare"])
        app.buttons["solve.entry.scan"].tap()
        capture("27-scan-prompt", waitingFor: any("scan.prompt.glare"))
        launch(["-scan-simulate", "ok", "-scan.autoCapture", "NO"])
        app.buttons["solve.entry.scan"].tap()
        XCTAssertTrue(any("scan.prompt.ready").waitForExistence(timeout: 10))
        app.buttons["scan.capture"].tap()
        capture("28-scan-second-face", waitingFor: any("scan.coach.R"))
        launch(["-scan-simulate", "denied"])
        app.buttons["solve.entry.scan"].tap()
        capture("29-scan-camera-off", waitingFor: app.buttons["scan.enterColours"])
        launch(["-scan-simulate", "ask"])
        app.buttons["solve.entry.scan"].tap()
        capture("30-scan-permission", waitingFor: app.buttons["scan.priming.continue"])
        // Review of a scanned cube with one sticker the scan could not decide (S3-09).
        launch(["-scan-simulate", "ok", "-scan-simulate-facelets", "UUUUUUUUURRRRRRRRR?FFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"])
        app.buttons["solve.entry.scan"].tap()
        capture("31-review-scan-uncertain", waitingFor: any("review.uncertain"))
    }

    func testScreenStatesLight() {
        theme = "light"
        walk()
    }

    func testScreenStatesDark() {
        theme = "dark"
        walk()
    }
}
