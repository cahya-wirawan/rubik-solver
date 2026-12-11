// The session controller's transition function (TDD §5.2): pure, deterministic, and checked
// against spec/session/vectors.json. Each transition carries the spec's ID so tests can prove
// every transition is covered. SessionRunner executes the effects.

public struct SessionStep: Equatable, Sendable {
    public var state: SessionState
    public var effects: [SessionEffect]
    /// The spec transition ID, "stale_result", or "ignored".
    public var transition: String
}

public enum SessionController {
    public static let budgetMs = 2000
    public static let retryBudgetMs = 8000

    public static func reduce(_ state: SessionState, _ event: SessionEvent) -> SessionStep {
        var s = state
        func step(_ id: String, _ effects: [SessionEffect] = []) -> SessionStep {
            SessionStep(state: s, effects: effects, transition: id)
        }
        let ignored = SessionStep(state: state, effects: [], transition: "ignored")
        let stale = SessionStep(state: state, effects: [], transition: "stale_result")

        // Results first: tagged with revision and request ID, and ignored when stale.
        switch event {
        case let .validated(revision, valid, failures):
            guard revision == state.revision else { return stale }
            guard state.screen == .review else { return ignored }
            s.validation = Validation(valid: valid, failures: failures)
            return step("review.validated")
        case let .solveFinished(requestID, revision, outcome, moves):
            guard let active = state.solve, active.requestID == requestID, active.revision == revision else {
                return stale
            }
            s.solve = nil
            switch outcome {
            case "ok":
                s.player = Playback(revision: revision, start: state.draft?.facelets ?? "", moves: moves, position: 0)
                if moves.isEmpty {
                    s.screen = .solved
                    return step("solving.finished_already_solved", [.saveRecord])
                }
                s.screen = .player
                return step("solving.finished_ok", [.persistPlayer])
            case "cancelled":
                s.screen = .review
                return step("solving.finished_cancelled")
            default:
                s.screen = .review
                s.failure = outcome
                return step("solving.finished_failure")
            }
        default:
            break
        }

        switch (state.screen, event) {
        case let (.home, .start(source, facelets)):
            s.revision += 1
            s.draft = Draft(facelets: facelets, source: source)
            s.validation = nil
            s.failure = nil
            s.player = nil
            s.screen = .entry
            return step("home.start", [.persistDraft])

        case (.home, .resume):
            guard state.draft != nil else { return ignored }
            s.screen = .entry
            return step("home.resume")

        case (.home, .reset):
            guard state.draft != nil else { return ignored }
            s = cleared(state)
            s.revision += 1
            return step("home.discard", [.clearDraft])

        case let (.entry, .edit(facelets)):
            s.revision += 1
            s.draft?.facelets = facelets
            s.validation = nil
            return step("entry.edit", [.persistDraft])

        case let (.review, .edit(facelets)):
            s.revision += 1
            s.draft?.facelets = facelets
            s.validation = nil
            s.failure = nil
            return step("review.edit", [.persistDraft, .validate(revision: s.revision, facelets: facelets)])

        case (.entry, .leave):
            s.screen = .home
            return step("entry.leave")

        case (.review, .leave):
            s.screen = .home
            s.validation = nil
            s.failure = nil
            return step("review.leave")

        case (.entry, .assembled):
            guard let draft = state.draft else { return ignored }
            s.screen = .review
            s.validation = nil
            s.failure = nil
            return step("entry.assembled", [.validate(revision: state.revision, facelets: draft.facelets)])

        case (.review, .backToEntry):
            s.screen = .entry
            s.validation = nil
            s.failure = nil
            return step("review.back_to_entry")

        case (.review, .confirm):
            guard state.validation?.valid == true, let draft = state.draft else { return ignored }
            return startSolve(&s, facelets: draft.facelets, budget: budgetMs, id: "review.confirm")

        case (.review, .retry):
            guard state.validation?.valid == true, let failure = state.failure, let draft = state.draft else {
                return ignored
            }
            let budget = failure == "budget_exhausted" ? retryBudgetMs : budgetMs
            return startSolve(&s, facelets: draft.facelets, budget: budget, id: "review.retry")

        case (.solving, .cancel):
            guard let active = state.solve else { return ignored }
            s.solve = nil
            s.screen = .review
            return step("solving.cancel", [.cancelSolve(requestID: active.requestID)])

        case (.review, .restored):
            guard let draft = state.draft else { return ignored }
            s.validation = nil
            return step("review.restored", [.validate(revision: state.revision, facelets: draft.facelets)])

        case (.solving, .restored):
            guard let active = state.solve, let draft = state.draft else { return ignored }
            s.solve = SolveRequestTag(requestID: state.nextRequestID, revision: active.revision, budgetMs: active.budgetMs)
            s.nextRequestID += 1
            return step("solving.restored", [.startSolve(requestID: state.nextRequestID, revision: active.revision,
                                                         facelets: draft.facelets, budgetMs: active.budgetMs)])

        case (.player, .stepForward):
            guard var player = state.player, player.position < player.moves.count else { return ignored }
            player.position += 1
            s.player = player
            if player.position == player.moves.count {
                s.screen = .solved
                return step("player.step_forward_last", [.persistPlayer, .saveRecord])
            }
            return step("player.step_forward", [.persistPlayer])

        case (.player, .stepBack):
            guard var player = state.player, player.position > 0 else { return ignored }
            player.position -= 1
            s.player = player
            return step("player.step_back", [.persistPlayer])

        case (.player, .mismatch):
            guard let draft = state.draft else { return ignored }
            s.revision += 1
            s.player = nil
            s.validation = nil
            s.failure = nil
            s.screen = .review
            return step("player.mismatch", [.persistDraft, .validate(revision: s.revision, facelets: draft.facelets)])

        case (.solved, .done):
            s = cleared(state)
            return step("solved.done", [.clearDraft])

        case (.entry, .reset), (.review, .reset), (.solving, .reset), (.player, .reset):
            s = cleared(state)
            s.revision += 1
            let cancel: [SessionEffect] = state.solve.map { [.cancelSolve(requestID: $0.requestID)] } ?? []
            return step("any.reset", cancel + [.clearDraft])

        default:
            return ignored
        }
    }

    private static func startSolve(_ s: inout SessionState, facelets: String, budget: Int, id: String) -> SessionStep {
        let request = SolveRequestTag(requestID: s.nextRequestID, revision: s.revision, budgetMs: budget)
        s.solve = request
        s.nextRequestID += 1
        s.failure = nil
        s.screen = .solving
        return SessionStep(state: s, effects: [.startSolve(requestID: request.requestID, revision: request.revision,
                                                           facelets: facelets, budgetMs: budget)],
                           transition: id)
    }

    /// Home with no draft; revision and request counters keep counting.
    private static func cleared(_ state: SessionState) -> SessionState {
        var s = SessionState()
        s.revision = state.revision
        s.nextRequestID = state.nextRequestID
        return s
    }
}
