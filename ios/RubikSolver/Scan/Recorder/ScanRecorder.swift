#if DEBUG
import Foundation
import Observation
import QuartzCore
import RubikCore
import UIKit

/// One scan recording session (S3-05, docs/scan-recordings.md): the scramble and its ground
/// truth, the bursts recorded so far, and the files. Frames are staged in a temporary folder
/// and moved to Documents/recordings/<set>/<id>/ on save, where session.json is written last.
@MainActor @Observable
final class ScanRecorder {
    struct Setup: Equatable {
        var set = "trial"
        var cubeLabel = "A"
        var cubeKind = "stickered"
        var lighting = "daylight"
        var note = ""
    }

    let setup: Setup
    let id: String
    let created: Date
    let scramble: String
    let facelets: String
    /// Host-clock seconds when the session started (presentation times are on this clock).
    private(set) var startTime = CACurrentMediaTime()
    private(set) var bursts: [RecordedBurst] = []
    let staging: URL

    /// The earlier session whose cube state this one keeps (nil: a new scramble).
    let reusing: RecordedSession?

    /// The ground truth was entered by hand, not reached by a scramble (scramble is "").
    var isEntered: Bool { scramble.isEmpty }

    /// A new session: a new scramble, the state of `earlier`, or a state `entered` by hand
    /// (checked again here; the scramble is then "").
    init(setup: Setup, reusing earlier: RecordedSession? = nil, entered: String? = nil) throws {
        self.setup = setup
        reusing = earlier
        created = Date()
        id = RecordingFormat.sessionID(date: created, suffix: UInt16.random(in: 0...UInt16.max))
        if let state = entered ?? earlier.flatMap({ $0.scramble.isEmpty ? $0.facelets : nil }) {
            guard try RubikCore.validate(state).isEmpty, state != FaceLetter.solvedFacelets else {
                throw RubikCoreError.invalidArgument
            }
            scramble = ""
            facelets = state
        } else if let earlier {
            scramble = earlier.scramble
            facelets = try RecordingFormat.facelets(after: scramble)  // recomputed, not trusted
        } else {
            var generator = SystemRandomNumberGenerator()
            scramble = RecordingFormat.scramble(using: &generator)
            facelets = try RecordingFormat.facelets(after: scramble)
        }
        Self.removeAbandonedStaging()
        staging = FileManager.default.temporaryDirectory.appendingPathComponent("recording-\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    }

    /// Frames of sessions left without saving (one session at a time, so any staging folder
    /// that exists when a new session starts is abandoned).
    private static func removeAbandonedStaging() {
        let temporary = FileManager.default.temporaryDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? []
        for name in names where name.hasPrefix("recording-") {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    /// Restarts the session clock when the cube is scrambled and recording begins.
    func startClock() { startTime = CACurrentMediaTime() }

    func hasNormalBurst(_ face: Character) -> Bool {
        bursts.contains { $0.face == String(face) && $0.condition == "normal" }
    }

    func burst(condition: String) -> RecordedBurst? { bursts.first { $0.condition == condition } }

    /// Records one burst through `pipeline`'s frame tap, replacing an earlier burst of the
    /// same face and condition (or, for a condition burst, of the same condition).
    func record(face: Character, condition: String, pipeline: CameraPipeline) async throws {
        let capture = await pipeline.captureSettings() ?? CameraPipeline.CaptureSettings()
        let collector = BurstCollector(face: face, condition: condition, directory: staging, sessionStart: startTime,
                                       guide: CameraPipeline.scanGuide)
        pipeline.setFrameTap { buffer, analysis, rotation, time in
            collector.take(buffer, analysis: analysis, rotation: rotation, time: time)
        }
        defer { pipeline.setFrameTap(nil) }
        let frames = try await collector.frames()
        let replaced = bursts.filter {
            $0.condition == condition && (condition != "normal" || $0.face == String(face))
        }
        for old in replaced where old.face != String(face) {
            for frame in old.frames { try? FileManager.default.removeItem(at: staging.appendingPathComponent(frame.file)) }
        }
        bursts.removeAll { old in replaced.contains(old) }
        bursts.append(RecordedBurst(face: String(face), condition: condition, verified: true,
                                    capture: .init(capture), frames: frames))
    }

    var isComplete: Bool { RecordingFormat.faceOrder.allSatisfy(hasNormalBurst) }

    var session: RecordedSession {
        let order: [String] = ["normal"] + RecordingFormat.conditions
        let sorted = bursts.sorted {
            let a = (order.firstIndex(of: $0.condition) ?? 99, RecordingFormat.faceOrder.firstIndex(of: Character($0.face)) ?? 9)
            let b = (order.firstIndex(of: $1.condition) ?? 99, RecordingFormat.faceOrder.firstIndex(of: Character($1.face)) ?? 9)
            return a < b
        }
        return RecordedSession(
            id: id, set: setup.set, created: RecordingFormat.timestamp(created),
            device: .init(model: Self.deviceModel, system: UIDevice.current.systemVersion, app: SettingsView.appVersion),
            cube: .init(label: setup.cubeLabel, kind: setup.cubeKind), lighting: setup.lighting, note: setup.note,
            scramble: scramble, facelets: facelets, bursts: sorted)
    }

    /// Moves the frames into Documents/recordings/<set>/<id>/ and writes session.json last.
    func save() throws -> URL {
        let json = try RecordingFormat.encode(session)
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil,
                                                    create: true)
        let folder = documents.appendingPathComponent("recordings/\(setup.set)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.moveItem(at: staging, to: destination)
        try json.write(to: destination.appendingPathComponent("session.json"), options: .atomic)
        return destination
    }

    func discard() {
        try? FileManager.default.removeItem(at: staging)
    }

    /// "iPhone15,2" (the simulator reports the simulated model).
    static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
#endif
