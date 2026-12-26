import Foundation
import Observation
import RubikCore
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
            let inMemory = arguments.contains("-in-memory-store") && !arguments.contains("-ui-test-store-fail")
            store = try SolveStore(url: inMemory ? nil : Self.storeURL(arguments: arguments))
        } catch {
            failure = String(describing: error)
        }
        self.store = store
        self.storageError = failure
        // The scan's captured faces live next to the store, so they are kept and deleted with
        // the draft; none with an in-memory store.
        if store != nil, !arguments.contains("-in-memory-store"), let url = try? Self.storeURL(arguments: arguments) {
            scanURL = url.deletingPathExtension().appendingPathExtension("scan.json")
        } else {
            scanURL = nil
        }
        // Restoration (TDD §5.2): back to the stored screen and draft. A state that no longer
        // decodes is dropped rather than guessed at.
        let restored = try? store?.loadDraft()
        self.session = SessionRunner(state: restored ?? SessionState(), store: store,
                                     solver: Self.solver(arguments: arguments))
        if restored != nil { session.send(.restored) }
        if restored?.draft?.source == "scan", let scanURL, let data = try? Data(contentsOf: scanURL),
           let snapshot = try? JSONDecoder().decode(ScanModel.Snapshot.self, from: data) {
            scan.restore(snapshot)
        }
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

    /// The tab shown (TDD §2.1); History's empty state can switch to Solve for the demo.
    var destination: Destination = .solve

    /// Starts the demo cube (TDD §2.2) on the Solve tab.
    func startDemo() {
        destination = .solve
        session.send(.start(source: "demo", facelets: CubeMath.demoFacelets))
        session.send(.assembled)
    }

    /// Settings › Delete all data (TDD §9): every record and the draft, in memory too.
    func deleteAllData() throws {
        try store?.deleteAll()
        scan.reset()
        if let scanURL { try? FileManager.default.removeItem(at: scanURL) }
        switch session.state.screen {
        case .solved: session.send(.done)
        case .home where session.state.draft == nil: break
        default: session.send(.reset)
        }
    }

    /// The store's file. Debug builds take `-ui-test-store NAME` for a store in the temporary
    /// directory that survives relaunches, and `-ui-test-reset-store` to start it empty.
    private static func storeURL(arguments: [String]) throws -> URL {
        #if DEBUG
        // `-ui-test-store-fail` drills the storage-unavailable state.
        if arguments.contains("-ui-test-store-fail") { throw PersistenceError.loadFailed("forced by -ui-test-store-fail") }
        if let name = UserDefaults.standard.string(forKey: "ui-test-store") {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).sqlite")
            if arguments.contains("-ui-test-reset-store") {
                for suffix in ["", "-wal", "-shm"] {
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
                }
            }
            return url
        }
        #endif
        return try SolveStore.defaultURL()
    }

    /// Stores the whole state when the app leaves the foreground, so a later launch returns
    /// to the same screen (session spec rules). Nothing is stored without a draft.
    func persistForBackground() {
        guard session.state.draft != nil else { return }
        store?.persistDraft(session.state)
    }

    /// Back to Solve home from an entry screen; the draft stays and can be resumed.
    func leaveEntry() { session.send(.leave) }

    /// The scan in progress (TDD §7.1). Kept here so leaving the scan screen and resuming
    /// the draft keeps the captured faces; a new scan starts empty. Saved to `scanURL` after
    /// every change, so the faces also survive the app being closed.
    let scan = ScanModel()
    private let scanURL: URL?

    func saveScan() {
        guard let scanURL, let data = try? JSONEncoder().encode(scan.snapshot) else { return }
        try? data.write(to: scanURL, options: .atomic)
    }

    /// Solve home › Scan: a new draft whose faces come from the camera.
    func startScan() {
        scan.reset()
        saveScan()
        session.send(.start(source: "scan", facelets: FaceEditing.blank))
    }

    /// All faces are captured: the scanned colours become the draft, then review (TDD §7.1
    /// step 5: the user confirms before solving). After a retake only that face's nine
    /// stickers change; the other faces keep what the draft has, including fixes applied.
    func finishScan(_ state: ScanState) {
        var facelets = state.facelets
        if let face = scan.retaking, let draft = session.state.draft?.facelets, draft.count == 54 {
            var letters = Array(draft)
            let scanned = Array(state.facelets)
            for k in face.index * 9..<face.index * 9 + 9 { letters[k] = scanned[k] }
            facelets = String(letters)
        }
        scan.finish(state, facelets: facelets)
        saveScan()
        session.send(.edit(facelets: facelets))
        session.send(.assembled)
    }

    /// Review › a face › Rescan (TDD §7.1 step 5, S3-09): capture that face again.
    func rescanFace(_ face: FaceLetter) {
        scan.retake(face)
        saveScan()
        session.send(.backToEntry)
    }

    /// Review › Edit for a scanned cube: the face editor, keeping the scan for markers.
    func editScanByHand() {
        scan.editingByHand = true
        saveScan()
        session.send(.backToEntry)
    }

    /// The camera is off or unavailable: enter the colours by hand instead (TDD §2.4).
    func switchScanToEditor() {
        scan.reset()
        session.send(.leave)
        session.send(.start(source: "editor", facelets: FaceEditing.blank))
    }
}
