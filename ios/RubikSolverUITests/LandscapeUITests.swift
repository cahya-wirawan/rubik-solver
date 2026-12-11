import XCTest

/// S2-09: no orientation lock, and state survives rotation (TDD §3.5). In landscape the player
/// and the face editor put the cube beside the controls.
@MainActor
final class LandscapeUITests: XCTestCase {
    /// "R U F" from solved; the solution is "F' U' R'".
    private let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-in-memory-store",
                               "-coach.entry.seen", "YES"] + extra
        app.launch()
        return app
    }

    private func rotate(_ app: XCUIApplication, to orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let landscape = orientation.isLandscape
        let rotated = expectation(for: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame
            return landscape == (frame.width > frame.height)
        }, evaluatedWith: nil)
        wait(for: [rotated], timeout: 10)
    }

    func testPlayerKeepsItsStepAndCubeViewAcrossRotation() {
        let app = launch(["-ui-test-draft", cube])
        let solve = app.buttons["review.solve"]
        XCTAssertTrue(solve.waitForExistence(timeout: 10))
        solve.tap()
        let next = app.buttons["player.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        let current = app.descendants(matching: .any)["player.current"]
        XCTAssertEqual(current.value as? String, "U'")
        let hidden = app.buttons["cube3d.hidden"]
        let showsHidden = hidden.exists
        if showsHidden { hidden.tap() }
        let hiddenLabel = showsHidden ? hidden.label : nil

        rotate(app, to: .landscapeLeft)
        XCTAssertEqual(current.value as? String, "U'", "the step was lost on rotation")
        if let hiddenLabel {
            XCTAssertEqual(hidden.label, hiddenLabel, "the cube view was rebuilt on rotation")
        }
        // Side by side: the cube is left of the move.
        let cube = showsHidden ? app.otherElements["player.cube3d"] : app.otherElements["player.net"]
        if cube.exists {
            XCTAssertLessThan(cube.frame.midX, current.frame.midX)
        }
        // Still playable in landscape.
        for _ in 0..<3 where !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertEqual(current.value as? String, "R'")

        rotate(app, to: .portrait)
        XCTAssertEqual(current.value as? String, "R'")
    }

    func testFaceEditorKeepsTheDraftAcrossRotation() {
        let app = launch([])
        app.buttons["solve.entry.editor"].tap()
        XCTAssertTrue(app.buttons["editor.done"].waitForExistence(timeout: 10))
        let sticker = app.buttons["editor.sticker.18"]
        for _ in 0..<3 where !sticker.exists {
            app.buttons["net.face.F"].tap()
            _ = sticker.waitForExistence(timeout: 5)
        }
        app.buttons["editor.palette.R"].tap()
        sticker.tap()
        let label = sticker.label
        XCTAssertTrue(label.contains("Red"), label)

        rotate(app, to: .landscapeRight)
        // Same face selected, same sticker, and the chosen colour still paints.
        XCTAssertTrue(sticker.waitForExistence(timeout: 5))
        XCTAssertEqual(sticker.label, label)
        let other = app.buttons["editor.sticker.19"]
        for _ in 0..<3 where !other.isHittable { app.swipeUp() }
        other.tap()
        XCTAssertTrue(other.label.contains("Red"), "the palette colour was lost on rotation: \(other.label)")

        rotate(app, to: .portrait)
        XCTAssertEqual(sticker.label, label)
    }
}
