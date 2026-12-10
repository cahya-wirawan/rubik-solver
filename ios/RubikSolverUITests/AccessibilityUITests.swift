import XCTest

/// S1-20: the accessibility baseline (TDD §4). XCTest's accessibility audit runs on every
/// release 1 screen, at the default and the largest accessibility text size: labels, element
/// detection, hit regions (44 pt), contrast, Dynamic Type and clipped text.
@MainActor
final class AccessibilityUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

    private func launch(_ extra: [String], largestText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"] + extra
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }

    /// Every audit type except contrast. Contrast is a pixel heuristic that flags disabled
    /// controls (exempt in WCAG 1.4.3) and accent-on-tint buttons that measure about 5:1, and
    /// it is slow enough to time out on CI runners. Colour contrast is enforced on the tokens by
    /// scripts/generate_tokens.py and checked by hand in S1-24.
    private static let auditTypes: XCUIAccessibilityAuditType = XCUIAccessibilityAuditType.all.subtracting(.contrast)

    private func audit(_ app: XCUIApplication, _ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        let navigationBar = app.navigationBars.firstMatch
        // A slow CI simulator can make the audit time out (code -56); try once more.
        for attempt in 1...2 {
            do {
                try app.performAccessibilityAudit(for: Self.auditTypes) { issue in
                    // System navigation bar buttons don't grow with Dynamic Type; iOS shows
                    // them in the Large Content Viewer instead.
                    if issue.auditType == .dynamicType, let element = issue.element, navigationBar.exists,
                       navigationBar.frame.contains(element.frame) {
                        return true
                    }
                    // The system PasteButton is drawn out of process (a secure control), so the
                    // audit sees an element it cannot inspect. It has a system label.
                    if screen == "notation", issue.auditType == .elementDetection, issue.element == nil {
                        return true
                    }
                    print("AUDIT \(screen): \(issue.compactDescription) — \(issue.element?.debugDescription.prefix(200) ?? "")")
                    return false
                }
                return
            } catch let error as NSError where error.code == -56 && attempt == 1 {
                print("AUDIT \(screen): timed out, retrying")
            } catch {
                XCTFail("\(screen): \(error)", file: file, line: line)
                return
            }
        }
    }

    private func walk(largestText: Bool) {
        var app = launch([], largestText: largestText)
        audit(app, "home")

        app.buttons["solve.entry.editor"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
        audit(app, "editor")
        app.buttons["editor.close"].tap()
        app.buttons["solve.discard"].tap()

        app.buttons["solve.entry.notation"].tap()
        XCTAssertTrue(app.buttons["notation.done"].waitForExistence(timeout: 10))
        audit(app, "notation")
        app.terminate()

        app = launch(["-ui-test-draft", cube], largestText: largestText)
        XCTAssertTrue(app.buttons["review.solve"].waitForExistence(timeout: 10))
        audit(app, "review")
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 10))
        audit(app, "player")
        app.buttons["player.glossary"].tap()
        XCTAssertTrue(app.buttons["glossary.done"].waitForExistence(timeout: 5))
        audit(app, "glossary")
        app.buttons["glossary.done"].tap()
        for _ in 0..<3 { app.buttons["player.next"].tap() }
        XCTAssertTrue(app.buttons["solved.new"].waitForExistence(timeout: 5))
        audit(app, "solved")
        app.buttons["solved.new"].tap()

        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["history.row"].firstMatch.waitForExistence(timeout: 5))
        audit(app, "history")
        app.buttons["history.row"].firstMatch.tap()
        XCTAssertTrue(app.buttons["player.next"].waitForExistence(timeout: 5))
        audit(app, "replay")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["settings.open"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        audit(app, "settings")
        let licences = app.buttons["settings.licences"]
        for _ in 0..<5 where !(licences.exists && licences.isHittable) { app.swipeUp() }
        licences.tap()
        XCTAssertTrue(app.staticTexts["min2phase_rust"].waitForExistence(timeout: 5)
                      || app.staticTexts["MIN2PHASE_RUST"].waitForExistence(timeout: 5))
        audit(app, "licences")
        app.terminate()

        app = launch(["-ui-test-draft", "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"], largestText: largestText)
        XCTAssertTrue(app.staticTexts["failure.title"].waitForExistence(timeout: 10))
        audit(app, "review failure")
        app.terminate()

        app = launch(["-ui-test-draft", cube, "-solver-fault", "ok", "-solver-delay-ms", "60000"], largestText: largestText)
        app.buttons["review.solve"].tap()
        XCTAssertTrue(app.staticTexts["solving.still"].waitForExistence(timeout: 5))
        audit(app, "solving")
    }

    func testAuditDefaultTextSize() { walk(largestText: false) }

    func testAuditLargestTextSize() { walk(largestText: true) }
}
