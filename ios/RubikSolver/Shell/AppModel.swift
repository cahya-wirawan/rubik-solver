import Foundation
import Observation
import RubikPersistence
import RubikSession

/// App-wide objects: the local store (TDD §9) and the session runner (TDD §5.2) that writes
/// to it. If the store cannot be opened, the app still solves; nothing is saved and
/// `storageError` says why.
@MainActor
@Observable
final class AppModel {
    let store: SolveStore?
    let session: SessionRunner
    let storageError: String?

    /// `-in-memory-store` starts with empty, unsaved storage (UI tests and screenshots).
    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        var store: SolveStore?
        var failure: String?
        do {
            store = try SolveStore(url: arguments.contains("-in-memory-store") ? nil : SolveStore.defaultURL())
        } catch {
            failure = String(describing: error)
        }
        self.store = store
        self.storageError = failure
        self.session = SessionRunner(store: store, solver: Self.solver(arguments: arguments))
        #if DEBUG
        // UI tests: `-ui-test-draft FACELETS` starts at review with that cube.
        if let draft = UserDefaults.standard.string(forKey: "ui-test-draft") {
            session.send(.start(source: "editor", facelets: draft))
            session.send(.assembled)
        }
        #endif
    }

    /// The core solver; Debug builds take `-solver-fault OUTCOME` to drill the §2.4 messages.
    private static func solver(arguments: [String]) -> CubeSolver {
        #if DEBUG
        let defaults = UserDefaults.standard
        if let outcome = defaults.string(forKey: "solver-fault") {
            // `-solver-delay-ms N` holds the result back, to drill the solving screen.
            return FixedOutcomeSolver(outcome: outcome, delay: .milliseconds(defaults.integer(forKey: "solver-delay-ms")))
        }
        #endif
        return CoreCubeSolver()
    }

    /// Back to Solve home from an entry screen; the draft stays and can be resumed.
    func leaveEntry() { session.send(.leave) }
}
