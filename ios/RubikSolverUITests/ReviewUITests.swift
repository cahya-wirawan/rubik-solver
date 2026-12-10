import XCTest

/// S1-15: each release 1 row of TDD §2.4 is reachable. Validation rows start from a Debug
/// `-ui-test-draft`; solve failures come from a Debug `-solver-fault` solver.
@MainActor
final class ReviewUITests: XCTestCase {
    private let scrambled = "DRLUUBFBRBLURRLRUBLRDDFDLFUFUFFDBRDUBRUFLLFDDBFLUBLRBD"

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

    private func expectFailure(_ app: XCUIApplication, title: String) {
        let element = app.staticTexts["failure.title"]
        XCTAssertTrue(element.waitForExistence(timeout: 10), "no failure card for \(title)")
        XCTAssertTrue(element.label.lowercased().contains(title.lowercased()), element.label)
        XCTAssertTrue(app.buttons["failure.primary"].exists)
    }

    func testColourCount() {
        let app = launch(["-ui-test-draft", "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"])
        expectFailure(app, title: "Too many red")
        app.buttons["failure.primary"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
    }

    func testPiece() {
        let app = launch(["-ui-test-draft", "UUUUUUUUUFRRRRRRRRFFRFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"])
        expectFailure(app, title: "piece can't exist")
    }

    func testUnsolvable() {
        let app = launch(["-ui-test-draft", "UUUUURUUURURRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"])
        expectFailure(app, title: "solved by turning")
    }

    private func solveFails(_ outcome: String) -> XCUIApplication {
        let app = launch(["-ui-test-draft", scrambled, "-solver-fault", outcome])
        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()
        return app
    }

    func testBudget() {
        let app = solveFails("budget_exhausted")
        expectFailure(app, title: "Still searching")
        XCTAssertTrue(app.buttons["failure.secondary"].exists)
        app.buttons["failure.secondary"].tap()
        XCTAssertTrue(app.buttons["solve.resume"].waitForExistence(timeout: 10), "draft kept on home")
    }

    func testTables() {
        let app = solveFails("tables_unavailable")
        expectFailure(app, title: "needs repair")
        app.buttons["failure.secondary"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
    }

    func testInternal() {
        let app = solveFails("internal_error")
        expectFailure(app, title: "went wrong")
        app.buttons["failure.secondary"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'RS-'")).firstMatch
            .waitForExistence(timeout: 5))
    }
}
