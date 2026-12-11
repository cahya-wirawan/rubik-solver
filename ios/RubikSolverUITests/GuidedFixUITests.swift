import XCTest

/// S2-04: guided fixes and the unsolvable-cube assistant (TDD §7.2). A single wrong sticker
/// is fixed in two taps at most; a flipped edge gets the assistant.
@MainActor
final class GuidedFixUITests: XCTestCase {
    /// spec/fixtures/fix-corpus.txt row recolor000: sticker 45 recoloured to R.
    private let oneWrongSticker = "LLUFURRRBDDLRRBUUFUBRLFUBLFLURDDBLUDFDBFLFUBDRDDLBRRFB"
    /// UR edge flipped on the solved cube.
    private let flippedEdge = "UUUUURUUURURRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ draft: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES", "-ui-test-draft", draft]
        app.launch()
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "missing \(element)")
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, "not hittable: \(element)")
    }

    func testASingleWrongStickerIsFixedInOneTap() {
        let app = launch(oneWrongSticker)
        XCTAssertTrue(app.staticTexts["failure.title"].waitForExistence(timeout: 10))
        let apply = app.buttons.matching(identifier: "fix.apply").firstMatch
        reveal(apply, in: app)
        XCTAssertTrue(apply.label.contains("to Green"), apply.label)
        apply.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review.valid"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["review.solve"].exists)
    }

    func testAFlippedEdgeGetsTheAssistant() {
        let app = launch(flippedEdge)
        XCTAssertTrue(app.staticTexts["failure.title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["fix.ambiguous"].waitForExistence(timeout: 5), "flips of any edge tie")
        let really = app.buttons["failure.secondary"]
        reveal(really, in: app)
        really.tap()
        let step = app.descendants(matching: .any)["assist.step.0"]
        XCTAssertTrue(step.waitForExistence(timeout: 5))
        XCTAssertTrue(step.label.contains("Flip the edge"), step.label)
        app.buttons["assist.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["review.valid"].waitForExistence(timeout: 10))
    }

    func testTheAssistantCanBeClosedWithoutChanges() {
        let app = launch(flippedEdge)
        let really = app.buttons["failure.secondary"]
        reveal(really, in: app)
        really.tap()
        XCTAssertTrue(app.buttons["assist.cancel"].waitForExistence(timeout: 5))
        app.buttons["assist.cancel"].tap()
        XCTAssertTrue(app.staticTexts["failure.title"].waitForExistence(timeout: 5))
    }
}
