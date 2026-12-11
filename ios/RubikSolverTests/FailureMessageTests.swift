import RubikCore
import Testing

@testable import RubikSolver

// S1-15: every release 1 row of TDD §2.4 has a message, chosen from the core's first failure.

private let tooManyRed = "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
private let reflectedCorner = "UUUUUUUUUFRRRRRRRRFFRFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
private let flippedEdge = "UUUUURUUURURRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

private func message(_ facelets: String) throws -> FailureMessage? {
    FailureMessage.forValidation(try RubikCore.validate(facelets))
}

@Test func aSolvedCubeHasNoMessage() throws {
    #expect(try message(FaceLetter.solvedFacelets) == nil)
}

@Test func colourCountNamesTheColourOverNine() throws {
    let found = try #require(try message(tooManyRed))
    #expect(found.kind == .count(.r))
    #expect(found.highlighted.contains(0))
    #expect(found.primary.0 == .editEntry)
}

@Test func unsetStickersReadAsIncomplete() throws {
    let found = try #require(try message(FaceEditing.blank))
    #expect(found.kind == .incomplete)
}

@Test func aReflectedCornerIsAPieceMessageWithItsStickers() throws {
    let found = try #require(try message(reflectedCorner))
    #expect(found.kind == .piece)
    #expect(found.highlighted == [8, 9, 20])
}

@Test func aFlippedEdgeIsUnsolvable() throws {
    let found = try #require(try message(flippedEdge))
    #expect(found.kind == .unsolvable)
    #expect(found.primary.0 == .editEntry)
}

@Test func solveOutcomesMapToTheirRows() {
    #expect(FailureMessage.forOutcome("budget_exhausted")?.kind == .budget)
    #expect(FailureMessage.forOutcome("budget_exhausted")?.primary.0 == .retry)
    #expect(FailureMessage.forOutcome("budget_exhausted")?.secondary?.0 == .leave)
    #expect(FailureMessage.forOutcome("tables_unavailable")?.kind == .tables)
    #expect(FailureMessage.forOutcome("tables_unavailable")?.primary.0 == .repair)
    #expect(FailureMessage.forOutcome("internal_error")?.kind == .internalError)
    #expect(FailureMessage.forOutcome("invalid_state")?.kind == .internalError)
    #expect(FailureMessage.forOutcome("internal_error")?.secondary?.0 == .copyDiagnosticID)
    #expect(FailureMessage.forOutcome("ok") == nil)
    #expect(FailureMessage.forOutcome("cancelled") == nil)
}

@Test func unsolvableOffersTheAssistant() throws {
    let found = try #require(try message(flippedEdge))
    #expect(found.secondary?.0 == .physicalFix)
}
