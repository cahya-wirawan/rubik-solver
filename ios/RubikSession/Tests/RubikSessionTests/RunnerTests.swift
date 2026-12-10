import RubikCore
import Testing

@testable import RubikSession

// The runner against the real core: validation and solving effects come back as events, and
// results for a superseded request are ignored (S1-10).

private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

@MainActor
private final class RecordingStore: SessionStore {
    var calls: [String] = []
    func persistDraft(_ state: SessionState) { calls.append("persist_draft") }
    func persistPlayer(_ state: SessionState) { calls.append("persist_player") }
    func saveRecord(_ state: SessionState) { calls.append("save_record") }
    func clearDraft() { calls.append("clear_draft") }
}

@MainActor
private func waitFor(_ runner: SessionRunner, _ condition: (SessionState) -> Bool) async {
    for _ in 0..<500 where !condition(runner.state) {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
private func scrambled(_ moves: String) throws -> String {
    guard case .moves(let m) = try RubikCore.parseMoves(moves) else { return "" }
    return try RubikCore.applyMoves(m, to: solved)
}

@MainActor
@Test func solvesAndPlaysToTheEnd() async throws {
    let store = RecordingStore()
    let runner = SessionRunner(store: store)
    let start = try scrambled("R U F' L2 D")
    runner.send(.start(source: "notation", facelets: start))
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
    #expect(runner.state.validation == Validation(valid: true, failures: []))
    runner.send(.confirm)
    await runner.settle()
    let player = try #require(runner.state.player)
    #expect(runner.state.screen == .player)
    guard case .moves(let moves) = try RubikCore.parseMoves(player.moves.joined(separator: " ")) else {
        Issue.record("solution does not parse")
        return
    }
    #expect(try RubikCore.applyMoves(moves, to: start) == solved)
    for _ in player.moves { runner.send(.stepForward) }
    #expect(runner.state.screen == .solved)
    runner.send(.done)
    #expect(runner.state.screen == .home)
    #expect(store.calls.first == "persist_draft")
    #expect(store.calls.contains("save_record"))
    #expect(store.calls.last == "clear_draft")
}

@MainActor
@Test func invalidCubeIsReportedWithCoreNames() async throws {
    let runner = SessionRunner()
    var parity = Array(solved)
    parity.swapAt(5, 7)
    parity.swapAt(10, 19)
    runner.send(.start(source: "editor", facelets: String(parity)))
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
    #expect(runner.state.validation == Validation(valid: false, failures: ["parity"]))
    runner.send(.confirm)
    #expect(runner.log.last == "ignored")
}

@MainActor
@Test func resetDuringASolveIgnoresItsResult() async throws {
    let runner = SessionRunner()
    // Superflip with the default 2 s budget: long enough to reset while it runs.
    let start = try scrambled("U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2")
    runner.send(.start(source: "notation", facelets: start))
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
    runner.send(.confirm)
    #expect(runner.state.screen == .solving)
    runner.send(.reset)
    await runner.settle()
    #expect(runner.state.screen == .home)
    #expect(runner.state.player == nil)
    #expect(runner.log.suffix(2) == ["any.reset", "stale_result"])
}

@MainActor
@Test func cancelReturnsToReviewAndTheLateResultIsStale() async throws {
    let runner = SessionRunner()
    let start = try scrambled("U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2")
    runner.send(.start(source: "notation", facelets: start))
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
    runner.send(.confirm)
    runner.send(.cancel)
    #expect(runner.state.screen == .review)
    await runner.settle()
    #expect(runner.state.screen == .review)
    #expect(runner.state.failure == nil)
    #expect(runner.log.last == "stale_result")
}

@MainActor
@Test func anInjectedSolverOutcomeReachesTheController() async throws {
    let runner = SessionRunner(solver: FixedOutcomeSolver(outcome: "tables_unavailable"))
    runner.send(.start(source: "editor", facelets: solved))
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
    runner.send(.confirm)
    await runner.settle()
    #expect(runner.state.screen == .review)
    #expect(runner.state.failure == "tables_unavailable")
}
