import CRubikCore
import Foundation
import Testing

@testable import RubikCore

// S1-08: moves, notation and the async solver across the C boundary. Every rubik_status and
// every solve outcome maps to a Swift value; the reachable ones are also reached end to end.

private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
private let superflip = "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2"

private func moves(_ text: String) throws -> [Move] {
    guard case .moves(let m) = try RubikCore.parseMoves(text) else {
        Issue.record("\(text) did not parse")
        return []
    }
    return m
}

// MARK: Status and outcome mapping

@Test(arguments: [
    (RUBIK_STATUS_INVALID_ARGUMENT, RubikCoreError.invalidArgument),
    (RUBIK_STATUS_NOT_IMPLEMENTED, .notImplemented),
    (RUBIK_STATUS_INTERNAL_ERROR, .internalError),
    (RUBIK_STATUS_UNSUPPORTED_VERSION, .unsupportedVersion),
    (RUBIK_STATUS_INVALID_STATE, .invalidState),
    (99, .unrecognizedStatus(99)),
])
func everyFailureStatusMapsToItsError(status: Int, error: RubikCoreError) {
    #expect(throws: error) { try RubikCoreError.check(Int32(status)) }
}

@Test func okStatusDoesNotThrow() throws {
    try RubikCoreError.check(Int32(RUBIK_STATUS_OK))
}

@Test func everySolveOutcomeMaps() {
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_OK)) == .ok)
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_INVALID_STATE)) == .invalidState)
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_BUDGET_EXHAUSTED)) == .budgetExhausted)
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_CANCELLED)) == .cancelled)
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_TABLES_UNAVAILABLE)) == .tablesUnavailable)
    #expect(SolveOutcome(Int32(RUBIK_SOLVE_INTERNAL_ERROR)) == .internalError)
    #expect(SolveOutcome(42) == .unrecognized(42))
}

@Test func everyRejectionReasonMaps() {
    typealias R = NotationRejection.Reason
    #expect(R(Int32(RUBIK_PARSE_UNKNOWN_TOKEN)) == .unknownToken)
    #expect(R(Int32(RUBIK_PARSE_INVALID_TURN)) == .invalidTurn)
    #expect(R(Int32(RUBIK_PARSE_WIDE_MOVE)) == .wideMove)
    #expect(R(Int32(RUBIK_PARSE_SLICE_MOVE)) == .sliceMove)
    #expect(R(Int32(RUBIK_PARSE_ROTATION)) == .rotation)
    #expect(R(Int32(RUBIK_PARSE_TOO_MANY_TOKENS)) == .tooManyTokens)
    #expect(R(77) == .unrecognized(77))
}

// MARK: Notation and moves

@Test func parsesAndPrintsNotation() throws {
    let parsed = try moves("R U2 F’ B")
    #expect(parsed == [Move(face: .r, quarterTurns: 1), Move(face: .u, quarterTurns: 2),
                       Move(face: .f, quarterTurns: 3), Move(face: .b, quarterTurns: 1)])
    #expect(parsed.map(\.description).joined(separator: " ") == "R U2 F' B")
    #expect(try RubikCore.parseMoves("  ") == .moves([]))
}

@Test func rejectionNamesTheToken() throws {
    #expect(try RubikCore.parseMoves("R Uw2 F") ==
        .rejected(NotationRejection(reason: .wideMove, tokenIndex: 1, token: "Uw2", byteOffset: 2, byteLength: 3)))
    #expect(try RubikCore.parseMoves("x′") ==
        .rejected(NotationRejection(reason: .rotation, tokenIndex: 0, token: "x′", byteOffset: 0, byteLength: 4)))
    guard case .rejected(let r) = try RubikCore.parseMoves("R′ U2  M F") else {
        Issue.record("expected a rejection")
        return
    }
    #expect(r.validPrefix(of: "R′ U2  M F") == "R′ U2  ")
}

@Test func unsupportedGrammarVersionThrows() {
    #expect(throws: RubikCoreError.unsupportedVersion) { try RubikCore.parseMoves("R", grammarVersion: 2) }
}

@Test func applyMatchesTheTDDGoldenFixture() throws {
    #expect(try RubikCore.applyMoves(moves("U"), to: solved) ==
        "UUUUUUUUUBBBRRRRRRRRRFFFFFFDDDDDDDDDFFFLLLLLLLLLBBBBBB")
    #expect(try RubikCore.applyMoves([], to: solved) == solved)
}

@Test func applyRejectsIllegalStatesAndMoves() {
    #expect(throws: RubikCoreError.invalidState) {
        try RubikCore.applyMoves([Move(face: .r, quarterTurns: 1)], to: String(solved.dropLast()))
    }
    #expect(throws: RubikCoreError.invalidArgument) {
        try RubikCore.applyMoves([Move(face: .r, quarterTurns: 4)], to: solved)
    }
}

// MARK: Solving

@Test func solvesAndTheSolutionReplays() async throws {
    let start = try RubikCore.applyMoves(moves("R U2 F' L D B2 R' U F2 D' L2 B U' R2 F D L'"), to: solved)
    let result = try await RubikCore.solve(start)
    #expect(result.outcome == .ok)
    #expect((1...21).contains(result.moves.count))
    #expect(try RubikCore.applyMoves(result.moves, to: start) == solved)
}

@Test func solvesTowardsATarget() async throws {
    let start = try RubikCore.applyMoves(moves("F2 D' R U' B L2"), to: solved)
    let target = try RubikCore.applyMoves(moves("L2 R2 U2 D2 F2 B2"), to: solved)
    let result = try await RubikCore.solve(start, target: target)
    #expect(result.outcome == .ok)
    #expect(try RubikCore.applyMoves(result.moves, to: start) == target)
}

@Test func solvedIsOkWithNoMoves() async throws {
    #expect(try await RubikCore.solve(solved) == SolveResult(outcome: .ok, moves: []))
}

@Test func illegalStartOrTargetIsAnOutcome() async throws {
    #expect(try await RubikCore.solve("U").outcome == .invalidState)
    #expect(try await RubikCore.solve(solved, target: "").outcome == .invalidState)
}

@Test func maxLengthOutOfRangeThrows() async {
    await #expect(throws: RubikCoreError.invalidArgument) {
        try await RubikCore.solve(solved, maxLength: RubikCore.maxSolutionLength + 1)
    }
}

@Test func budgetExhaustedWhenNoShortEnoughSolution() async throws {
    let start = try RubikCore.applyMoves(moves(superflip), to: solved)
    let result = try await RubikCore.solve(start, budget: .milliseconds(50), maxLength: 19, fallbackLength: nil)
    #expect(result == SolveResult(outcome: .budgetExhausted, moves: []))
}

@Test func cancellingTheTaskStopsTheSearch() async throws {
    let start = try RubikCore.applyMoves(moves(superflip), to: solved)
    let began = ContinuousClock.now
    // No 19-move solution exists, so only cancellation ends this before 60 s.
    let task = Task { try await RubikCore.solve(start, budget: .seconds(60), maxLength: 19, fallbackLength: nil) }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    #expect(try await task.value == SolveResult(outcome: .cancelled, moves: []))
    #expect(ContinuousClock.now - began < .seconds(10))
}

@Test func alreadyCancelledTaskReturnsCancelled() async throws {
    let start = try RubikCore.applyMoves(moves(superflip), to: solved)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await RubikCore.solve(start, budget: .seconds(60), maxLength: 19, fallbackLength: nil)
    }
    #expect(try await task.value.outcome == .cancelled)
}

@Test func prepareAndRepairLeaveTheSolverReady() async throws {
    #expect(try await RubikCore.prepareSolver())
    #expect(try await RubikCore.prepareSolver(repair: true))
}

@Test func fallbackLengthOutOfRangeThrows() async {
    await #expect(throws: RubikCoreError.invalidArgument) {
        try await RubikCore.solve(solved, fallbackLength: RubikCore.maxSolutionLength + 1)
    }
}

/// Every corner twisted and every edge flipped (solver corpus, hard group): about 2.5 s to
/// find a 21-move solution in a Release build, milliseconds at 22.
private let allTwistedAllFlipped = "LBBLURFFRFUUFRBFDDLUULFRLDDFFRLDRLBBBUUBLFBDDRUURBLRDD"

@Test func fallsBackToALongerSolutionWhenThePreferredLengthRunsOutOfTime() async throws {
    let withoutFallback = try await RubikCore.solve(allTwistedAllFlipped, budget: .milliseconds(300),
                                                    fallbackLength: nil)
    #expect(withoutFallback.outcome == .budgetExhausted)

    let result = try await RubikCore.solve(allTwistedAllFlipped)  // defaults: 2 s, 21, fallback 22
    #expect(result.outcome == .ok)
    #expect((1...22).contains(result.moves.count))
    #expect(try RubikCore.applyMoves(result.moves, to: allTwistedAllFlipped) == solved)
}
