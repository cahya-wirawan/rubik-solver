import AVFoundation
import CoreGraphics
import RubikCore

/// Where the scan screen's frames come from: the camera, or (Debug builds) a simulation for
/// the simulator and UI tests.
@MainActor
protocol ScanCamera: AnyObject {
    var onFrame: ((FrameAnalysis) -> Void)? { get set }
    var onState: ((CameraPipeline.State) -> Void)? { get set }
    /// The capture session to preview; nil for a simulation.
    var session: AVCaptureSession? { get }
    var hasTorch: Bool { get }
    /// Camera access has not been asked for yet: explain before the system prompt (TDD §2.2).
    var needsPermission: Bool { get }
    func start(guide: CGRect)
    func stop()
    func setTorch(_ on: Bool)
    /// Locks exposure, white balance and focus (TDD §7.1 step 3), or releases them.
    func lock(_ on: Bool)
}

/// The back camera through `CameraPipeline` (S3-06).
@MainActor
final class LiveScanCamera: ScanCamera {
    private let pipeline = CameraPipeline()
    var onFrame: ((FrameAnalysis) -> Void)?
    var onState: ((CameraPipeline.State) -> Void)?
    var session: AVCaptureSession? { pipeline.session }
    var hasTorch: Bool { pipeline.hasTorch }

    init() {
        pipeline.onUpdate = { [weak self] in self?.onFrame?($0.analysis) }
        pipeline.onState = { [weak self] in self?.onState?($0) }
    }

    func start(guide: CGRect) {
        pipeline.setGuide(guide)
        pipeline.start()
    }

    var needsPermission: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined }

    func stop() { pipeline.stop() }
    func setTorch(_ on: Bool) { pipeline.setTorch(on) }
    func lock(_ on: Bool) { on ? pipeline.lockCapture() : pipeline.unlockCapture() }
}

#if DEBUG
/// Simulated frames ten times a second (launch argument `-scan-simulate MODE`): a quality
/// flag name (`lowLight`, `glare`, `blur`, `noGrid`, `clipped`, `tooSmall`, `skewed`) gives
/// frames with that flag; `ok` gives clean frames of the face the scan asks for, read from
/// `-scan-simulate-facelets FACELETS` (default solved) in the default colours, and
/// `-scan-simulate-retake FACELETS` while one face is rescanned; `denied` and
/// `unavailable` report that camera state; `ask` and `ask-deny` first need permission, then
/// are granted (as `ok`) or denied. Debug builds only.
@MainActor
final class SimulatedScanCamera: ScanCamera {
    var onFrame: ((FrameAnalysis) -> Void)?
    var onState: ((CameraPipeline.State) -> Void)?
    var session: AVCaptureSession? { nil }
    var hasTorch: Bool { true }
    /// The face the scan wants next; the simulation shows it.
    var face: () -> FaceLetter? = { nil }
    /// Whether one face is being rescanned; then `-scan-simulate-retake FACELETS` is shown.
    var retaking: () -> Bool = { false }

    private var mode: String
    private let facelets: [Character]
    private let retakeFacelets: [Character]?
    private var timer: Timer?
    private(set) var locked = false
    var needsPermission: Bool { mode.hasPrefix("ask") }

    /// Typical CIELAB of the default colours.
    static let palette: [Character: SIMD3<Float>] = [
        "U": [92, 0, 2], "R": [45, 62, 40], "F": [58, -52, 30],
        "D": [86, -6, 78], "L": [64, 42, 66], "B": [38, 12, -55],
    ]

    /// A letter outside URFDLB (e.g. "?") simulates a sticker of no cube colour: grey.
    init(mode: String, facelets: String?, retake: String? = nil) {
        self.mode = mode
        self.facelets = Array(facelets ?? FaceLetter.solvedFacelets)
        self.retakeFacelets = retake.map(Array.init)
    }

    static func fromLaunchArguments() -> SimulatedScanCamera? {
        let defaults = UserDefaults.standard
        guard let mode = defaults.string(forKey: "scan-simulate") else { return nil }
        return SimulatedScanCamera(mode: mode, facelets: defaults.string(forKey: "scan-simulate-facelets"),
                                   retake: defaults.string(forKey: "scan-simulate-retake"))
    }

    func start(guide: CGRect) {
        if mode.hasPrefix("ask") { mode = mode == "ask-deny" ? "denied" : "ok" }
        switch mode {
        case "denied": onState?(.unauthorized)
        case "unavailable": onState?(.unavailable("simulated"))
        default:
            onState?(.running)
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick(guide: guide) }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func setTorch(_ on: Bool) {}
    func lock(_ on: Bool) { locked = on }

    private func tick(guide: CGRect) {
        let flags: [String: FrameQuality] = [
            "lowLight": .lowLight, "glare": .glare, "blur": .blur, "noGrid": .noGrid,
            "clipped": .clipped, "tooSmall": .tooSmall, "skewed": .skewed,
        ]
        let quality = flags[mode] ?? []
        guard !quality.contains(.noGrid) else {
            onFrame?(FrameAnalysis(quality: quality))
            return
        }
        let face = face() ?? .f
        let inset = guide.insetBy(dx: guide.width * 0.08, dy: guide.height * 0.08)
        let corners = [CGPoint(x: inset.minX, y: inset.minY), CGPoint(x: inset.maxX, y: inset.minY),
                       CGPoint(x: inset.maxX, y: inset.maxY), CGPoint(x: inset.minX, y: inset.maxY)]
        let shown = retaking() ? retakeFacelets ?? facelets : facelets
        let cells = (0..<9).map { k in
            CellSample(lab: Self.palette[shown[face.index * 9 + k]] ?? [50, 0, 0])
        }
        onFrame?(FrameAnalysis(quality: quality, corners: corners, cells: cells))
    }
}
#endif
