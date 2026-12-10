import CRubikCore
import Dispatch

/// How a solve ended (TDD §7.3).
public enum SolveOutcome: Equatable, Sendable {
    /// `SolveResult.moves` hold a solution the core verified by replay (empty if already there).
    case ok
    /// The start or target is not a legal, solvable cube.
    case invalidState
    /// No solution within the time budget. Retryable.
    case budgetExhausted
    /// The task was cancelled.
    case cancelled
    /// Solver tables missing or corrupt. Retryable; `RubikCore.prepareSolver(repair: true)`.
    case tablesUnavailable
    /// A solution failed verification, or a bug. Nothing is played back.
    case internalError
    /// An outcome added to the core after this wrapper was written.
    case unrecognized(Int32)

    init(_ raw: rubik_solve_outcome) {
        switch raw {
        case Int32(RUBIK_SOLVE_OK): self = .ok
        case Int32(RUBIK_SOLVE_INVALID_STATE): self = .invalidState
        case Int32(RUBIK_SOLVE_BUDGET_EXHAUSTED): self = .budgetExhausted
        case Int32(RUBIK_SOLVE_CANCELLED): self = .cancelled
        case Int32(RUBIK_SOLVE_TABLES_UNAVAILABLE): self = .tablesUnavailable
        case Int32(RUBIK_SOLVE_INTERNAL_ERROR): self = .internalError
        default: self = .unrecognized(raw)
        }
    }
}

public struct SolveResult: Equatable, Sendable {
    public let outcome: SolveOutcome
    /// The verified solution; empty unless `outcome` is `.ok`.
    public let moves: [Move]
}

/// Owns a core cancellation token; destroyed when the solve and its cancellation handler
/// have both let go of it.
private final class CancelToken: @unchecked Sendable {
    let raw: OpaquePointer

    init() throws {
        guard let raw = rubik_cancel_token_create() else { throw RubikCoreError.internalError }
        self.raw = raw
    }

    func cancel() { rubik_cancel_token_cancel(raw) }

    deinit { rubik_cancel_token_destroy(raw) }
}

extension RubikCore {
    /// Longest solution the core accepts as `maxLength`.
    public static let maxSolutionLength = Int(RUBIK_MAX_SOLUTION_MOVES)

    /// Solves `facelets` towards `target` (solved if nil) on a background thread.
    ///
    /// Cancelling the calling task stops the search, and the result is `.cancelled`. Every
    /// solution is verified by replay inside the core. If no solution of at most `maxLength`
    /// moves turns up within 3/4 of the budget, the rest goes to a search of at most
    /// `fallbackLength` moves (nil, or not longer than `maxLength`: no fallback). Throws only
    /// for core failures, such as a length outside 0…25; an illegal cube is the
    /// `.invalidState` outcome.
    public static func solve(_ facelets: String, target: String? = nil, budget: Duration = .seconds(2),
                             maxLength: Int = 21, fallbackLength: Int? = 22) async throws -> SolveResult {
        let token = try CancelToken()
        let millis = budget.components.seconds * 1000 + budget.components.attoseconds / 1_000_000_000_000_000
        let budgetMs = UInt32(clamping: max(0, millis))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try solveBlocking(facelets, target: target, budgetMs: budgetMs, maxLength: maxLength,
                                          fallbackLength: fallbackLength,
                                          token: token)
                    })
                }
            }
        } onCancel: {
            token.cancel()
        }
    }

    private static func solveBlocking(_ facelets: String, target: String?, budgetMs: UInt32, maxLength: Int,
                                      fallbackLength: Int?,
                                      token: CancelToken) throws -> SolveResult {
        let start = Array(facelets.utf8)
        let goal = target.map { Array($0.utf8) }
        var result = rubik_solve_result()
        let status = start.withUnsafeBufferPointer { startBuffer in
            startBuffer.withMemoryRebound(to: CChar.self) { startChars in
                withOptionalChars(goal) { goalChars, goalCount in
                    var request = rubik_solve_request(
                        facelets: startChars.baseAddress, facelets_length: startChars.count,
                        target: goalChars, target_length: goalCount,
                        budget_ms: budgetMs, max_length: Int32(clamping: maxLength), cancel: token.raw,
                        fallback_length: Int32(clamping: fallbackLength ?? 0))
                    return rubik_solve(&request, &result)
                }
            }
        }
        try RubikCoreError.check(status)
        return SolveResult(outcome: SolveOutcome(result.outcome),
                           moves: try Move.list(&result.moves, count: Int(result.move_count)))
    }

    /// Calls `body` with a C pointer to `bytes` and their count, or (nil, 0) for nil. A non-nil
    /// empty array still gets a non-nil pointer, so the core reports it as an invalid target.
    private static func withOptionalChars<R>(_ bytes: [UInt8]?,
                                             _ body: (UnsafePointer<CChar>?, Int) -> R) -> R {
        guard let bytes else { return body(nil, 0) }
        let storage = bytes.isEmpty ? [0] : bytes
        return storage.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in body(chars.baseAddress, bytes.count) }
        }
    }

    /// Builds and verifies the solver tables now, off the calling thread; with `repair`,
    /// discards and rebuilds them ("Solver data needs repair", TDD §2.4). True if the solver
    /// is usable afterwards.
    public static func prepareSolver(repair: Bool = false) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    var ready: Int32 = 0
                    try RubikCoreError.check(rubik_prepare_solver(repair ? 1 : 0, &ready))
                    return ready != 0
                })
            }
        }
    }
}
