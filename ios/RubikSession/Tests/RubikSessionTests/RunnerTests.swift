import Foundation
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

// S1-16: cancel, retry and the stale-result guard with a solver whose answers we release by hand.

private actor Gate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        open = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Answers call n with `answers[n]` once `gates[n]` opens, ignoring cancellation, like a search
/// that finishes just after it was cancelled.
private final class ScriptedSolver: CubeSolver, @unchecked Sendable {
    let gates: [Gate]
    let answers: [(String, [String])]
    private let lock = NSLock()
    private var calls: [(facelets: String, budgetMs: Int)] = []

    init(_ answers: [(String, [String])]) {
        self.answers = answers
        self.gates = answers.map { _ in Gate() }
    }

    var received: [(facelets: String, budgetMs: Int)] { lock.withLock { calls } }

    func solve(_ facelets: String, budgetMs: Int) async -> (outcome: String, moves: [String]) {
        let n = lock.withLock { calls.append((facelets, budgetMs)); return calls.count - 1 }
        await gates[n].wait()
        return answers[n]
    }
}

@MainActor
private func reachReview(_ runner: SessionRunner) async {
    runner.send(.assembled)
    await waitFor(runner) { $0.validation != nil }
}

@MainActor
@Test func editingDuringASearchNeverShowsTheOldSolution() async throws {
    let first = try scrambled("R")
    let second = try scrambled("U")
    let solver = ScriptedSolver([("ok", ["R'"]), ("ok", ["U'"])])
    let runner = SessionRunner(solver: solver)

    runner.send(.start(source: "editor", facelets: first))
    await reachReview(runner)
    runner.send(.confirm)
    #expect(runner.state.screen == .solving)
    let oldRequest = try #require(runner.state.solve?.requestID)

    // Cancel, edit the cube, and solve the new state.
    runner.send(.cancel)
    runner.send(.backToEntry)
    runner.send(.edit(facelets: second))
    await reachReview(runner)
    runner.send(.confirm)
    let newRequest = try #require(runner.state.solve?.requestID)
    #expect(newRequest != oldRequest)

    // The old search answers while the new one is still running: ignored.
    await solver.gates[0].release()
    await waitFor(runner) { _ in runner.log.last == "stale_result" }
    #expect(runner.log.last == "stale_result")
    #expect(runner.state.screen == .solving)
    #expect(runner.state.player == nil)

    await solver.gates[1].release()
    await runner.settle()
    #expect(runner.state.screen == .player)
    #expect(runner.state.player?.moves == ["U'"])
    #expect(runner.state.player?.start == second)
}

@MainActor
@Test func aResultAfterCancelIsIgnoredOnReview() async throws {
    let start = try scrambled("F")
    let solver = ScriptedSolver([("ok", ["F'"])])
    let runner = SessionRunner(solver: solver)
    runner.send(.start(source: "editor", facelets: start))
    await reachReview(runner)
    runner.send(.confirm)
    runner.send(.cancel)
    #expect(runner.state.screen == .review)
    await solver.gates[0].release()
    await runner.settle()
    #expect(runner.state.screen == .review)
    #expect(runner.state.player == nil)
    #expect(runner.state.failure == nil)
    #expect(runner.log.last == "stale_result")
}

@MainActor
@Test func retryAfterRunningOutOfTimeUsesTheLongerBudget() async throws {
    let start = try scrambled("L")
    let solver = ScriptedSolver([("budget_exhausted", []), ("ok", ["L'"])])
    let runner = SessionRunner(solver: solver)
    runner.send(.start(source: "editor", facelets: start))
    await reachReview(runner)
    runner.send(.confirm)
    await solver.gates[0].release()
    await runner.settle()
    #expect(runner.state.screen == .review)
    #expect(runner.state.failure == "budget_exhausted")

    runner.send(.retry)
    #expect(runner.state.screen == .solving)
    await solver.gates[1].release()
    await runner.settle()
    #expect(runner.state.screen == .player)
    #expect(solver.received.map(\.budgetMs) == [2000, 8000])
}

@MainActor
@Test func cancellingTheCoreSolveEndsTheSearch() async throws {
    // FixedOutcomeSolver sleeps like a long search; cancel reaches it through task cancellation.
    let runner = SessionRunner(solver: FixedOutcomeSolver(outcome: "ok", moves: ["R'"], delay: .seconds(30)))
    let start = try scrambled("R")
    runner.send(.start(source: "editor", facelets: start))
    await reachReview(runner)
    runner.send(.confirm)
    let clock = ContinuousClock()
    let began = clock.now
    runner.send(.cancel)
    await runner.settle()
    #expect(clock.now - began < .seconds(5))
    #expect(runner.state.screen == .review)
    #expect(runner.state.player == nil)
}
