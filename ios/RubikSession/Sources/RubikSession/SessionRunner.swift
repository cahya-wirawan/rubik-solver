import Observation
import RubikCore

/// Where the runner stores the draft, player position and finished solves. Core Data arrives
/// in S1-11; until then the app uses `NoSessionStore`.
@MainActor
public protocol SessionStore: AnyObject {
    func persistDraft(_ state: SessionState)
    func persistPlayer(_ state: SessionState)
    func saveRecord(_ state: SessionState)
    func clearDraft()
}

/// Solves a cube for the runner. `CoreCubeSolver` calls RubikCore; tests and Debug builds can
/// substitute one that returns a chosen outcome.
public protocol CubeSolver: Sendable {
    /// The TDD §7.3 outcome name and, for "ok", the moves in notation.
    func solve(_ facelets: String, budgetMs: Int) async -> (outcome: String, moves: [String])
}

public struct CoreCubeSolver: CubeSolver {
    public init() {}
    public func solve(_ facelets: String, budgetMs: Int) async -> (outcome: String, moves: [String]) {
        do {
            let result = try await RubikCore.solve(facelets, budget: .milliseconds(budgetMs))
            return (result.outcome.specName, result.moves.map(\.description))
        } catch {
            return ("internal_error", [])
        }
    }
}

/// Always ends with `outcome` (no moves unless "ok" with `moves`) after `delay`; for tests and
/// fault drills. Cancelling during the delay ends with "cancelled", as the core does.
public struct FixedOutcomeSolver: CubeSolver {
    public let outcome: String
    public let moves: [String]
    public let delay: Duration
    public init(outcome: String, moves: [String] = [], delay: Duration = .zero) {
        self.outcome = outcome
        self.moves = moves
        self.delay = delay
    }
    public func solve(_ facelets: String, budgetMs: Int) async -> (outcome: String, moves: [String]) {
        if delay > .zero {
            do { try await Task.sleep(for: delay) } catch { return ("cancelled", []) }
        }
        return (outcome, moves)
    }
}

@MainActor
public final class NoSessionStore: SessionStore {
    public init() {}
    public func persistDraft(_ state: SessionState) {}
    public func persistPlayer(_ state: SessionState) {}
    public func saveRecord(_ state: SessionState) {}
    public func clearDraft() {}
}

/// Runs the session controller on the main actor: applies events with
/// `SessionController.reduce` and executes the effects. Validation and solving go through
/// RubikCore; their results come back as events tagged with revision and request ID, so the
/// controller decides whether they are stale. One solve task at a time per request ID.
@MainActor
@Observable
public final class SessionRunner {
    public private(set) var state: SessionState
    /// Transition IDs in order, for diagnostics and tests.
    public private(set) var log: [String] = []

    @ObservationIgnored private let store: SessionStore
    @ObservationIgnored private let solver: CubeSolver
    @ObservationIgnored private var solveTasks: [Int: Task<Void, Never>] = [:]

    public init(state: SessionState = SessionState(), store: SessionStore? = nil, solver: CubeSolver = CoreCubeSolver()) {
        self.state = state
        self.store = store ?? NoSessionStore()
        self.solver = solver
    }

    public func send(_ event: SessionEvent) {
        let step = SessionController.reduce(state, event)
        state = step.state
        log.append(step.transition)
        for effect in step.effects { perform(effect) }
    }

    /// Waits until no solve task is running (tests and previews).
    public func settle() async {
        while let task = solveTasks.values.first {
            await task.value
        }
    }

    private func perform(_ effect: SessionEffect) {
        switch effect {
        case let .validate(revision, facelets):
            let event: SessionEvent
            do {
                let failures = try RubikCore.validate(facelets)
                event = .validated(revision: revision, valid: failures.isEmpty, failures: failures.map(\.kind.specName))
            } catch {
                event = .validated(revision: revision, valid: false, failures: ["internal_error"])
            }
            // Delivered as a separate event, as an asynchronous result would be.
            Task { @MainActor [weak self] in self?.send(event) }

        case let .startSolve(requestID, revision, facelets, budgetMs):
            let solver = self.solver
            solveTasks[requestID] = Task { @MainActor [weak self] in
                let result = await solver.solve(facelets, budgetMs: budgetMs)
                self?.solveTasks[requestID] = nil
                self?.send(.solveFinished(requestID: requestID, revision: revision, outcome: result.outcome,
                                          moves: result.moves))
            }

        case let .cancelSolve(requestID):
            solveTasks[requestID]?.cancel()

        case .persistDraft: store.persistDraft(state)
        case .persistPlayer: store.persistPlayer(state)
        case .saveRecord: store.saveRecord(state)
        case .clearDraft: store.clearDraft()
        }
    }
}

extension SolveOutcome {
    /// TDD §7.3 name, as used by the session spec.
    var specName: String {
        switch self {
        case .ok: return "ok"
        case .invalidState: return "invalid_state"
        case .budgetExhausted: return "budget_exhausted"
        case .cancelled: return "cancelled"
        case .tablesUnavailable: return "tables_unavailable"
        case .internalError: return "internal_error"
        case .unrecognized: return "internal_error"
        }
    }
}

extension ValidationFailure.Kind {
    /// Core name of the failure kind (spec/fixtures/validation.txt).
    var specName: String {
        switch self {
        case .wrongLength: return "wrong_length"
        case .unknownSticker: return "unknown_sticker"
        case .wrongCenter: return "wrong_center"
        case .colorCount: return "color_count"
        case .unknownPiece: return "unknown_piece"
        case .duplicatePiece: return "duplicate_piece"
        case .edgeFlip: return "edge_flip"
        case .cornerTwist: return "corner_twist"
        case .parity: return "parity"
        case let .unrecognized(raw): return "unrecognized_\(raw)"
        }
    }
}
