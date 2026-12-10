import RubikCore
import Testing

@testable import RubikSolver

// S1-14: malformed tokens are marked with a reason, and the preview holds the last valid prefix.

private let solved = FaceLetter.solvedFacelets

@Test func validTextPreviewsTheWholeSequence() {
    let reading = NotationReading("U")
    #expect(reading.rejection == nil)
    #expect(reading.moveCount == 1)
    #expect(reading.facelets == "UUUUUUUUUBBBRRRRRRRRRFFFFFFDDDDDDDDDFFFLLLLLLLLLBBBBBB")  // TDD §6 golden fixture
}

@Test func emptyTextIsTheSolvedCube() {
    let reading = NotationReading("  ")
    #expect(reading.moveCount == 0)
    #expect(reading.facelets == solved)
}

@Test func aRejectedTokenKeepsThePreviewAtTheValidPrefix() throws {
    let reading = NotationReading("R U Rw F")
    let rejection = try #require(reading.rejection)
    #expect(rejection.reason == .wideMove)
    #expect(rejection.token == "Rw")
    #expect(reading.moveCount == 2)
    #expect(reading.facelets == NotationReading("R U").facelets)
    let underlined = reading.marked.runs.filter { $0.underlineStyle != nil }
    #expect(underlined.count == 1)
    #expect(underlined.first.map { String(reading.marked[$0.range].characters) } == "Rw")
}

@Test(arguments: [
    ("R X", NotationRejection.Reason.unknownToken),
    ("R3", .invalidTurn),
    ("Uw", .wideMove),
    ("M2", .sliceMove),
    ("y'", .rotation),
    (Array(repeating: "R", count: 201).joined(separator: " "), .tooManyTokens),
])
func everyReasonHasItsOwnMessageNamingTheToken(text: String, reason: NotationRejection.Reason) throws {
    let rejection = try #require(NotationReading(text).rejection)
    #expect(rejection.reason == reason)
    let message = String(localized: NotationEntryView.reason(rejection))
    #expect(message.contains(rejection.token))
}

@Test func typographicPrimesAreAccepted() {
    #expect(NotationReading("R′ U’").rejection == nil)
    #expect(NotationReading("R′ U’").facelets == NotationReading("R' U'").facelets)
}
