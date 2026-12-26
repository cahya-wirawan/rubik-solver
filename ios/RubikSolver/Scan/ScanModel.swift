import Foundation
import Observation
import RubikCore

/// The one-line prompt for a camera frame (TDD §2.3 Scan: low light, glare, blur and framing
/// each have a prompt). A frame with several problems shows the one to fix first: light,
/// then steadiness, then reflections, then framing.
enum ScanPrompt: CaseIterable, Equatable {
    case lowLight, blur, glare, noGrid, clipped, tooSmall, skewed
    /// A clean frame that shows a face already captured.
    case sameFace
    /// A clean frame that moved since the last one (TDD §2.3: unstable framing).
    case unsteady
    /// Clean and steady: auto-capture is about to take it.
    case hold
    /// Clean and steady, auto-capture off: tap the shutter.
    case ready

    /// The flag each prompt answers, in the order prompts are chosen.
    static let priority: [(FrameQuality, ScanPrompt)] = [
        (.lowLight, .lowLight), (.blur, .blur), (.glare, .glare), (.noGrid, .noGrid),
        (.clipped, .clipped), (.tooSmall, .tooSmall), (.skewed, .skewed),
    ]

    init(_ quality: FrameQuality) {
        self = Self.priority.first { quality.contains($0.0) }?.1 ?? .ready
    }

    var text: LocalizedStringResource {
        switch self {
        case .lowLight: return Strings.scanPromptLowlight
        case .blur: return Strings.scanPromptBlur
        case .glare: return Strings.scanPromptGlare
        case .noGrid: return Strings.scanPromptNogrid
        case .clipped: return Strings.scanPromptClipped
        case .tooSmall: return Strings.scanPromptToosmall
        case .skewed: return Strings.scanPromptSkewed
        case .sameFace: return Strings.scanPromptSameface
        case .unsteady: return Strings.scanPromptUnsteady
        case .hold: return Strings.scanPromptAuto
        case .ready: return Strings.scanPromptReady
        }
    }

    /// Stable identifier for UI tests.
    var id: String {
        switch self {
        case .lowLight: return "lowLight"
        case .blur: return "blur"
        case .glare: return "glare"
        case .noGrid: return "noGrid"
        case .clipped: return "clipped"
        case .tooSmall: return "tooSmall"
        case .skewed: return "skewed"
        case .sameFace: return "sameFace"
        case .unsteady: return "unsteady"
        case .hold: return "hold"
        case .ready: return "ready"
        }
    }
}

/// One scan in progress (TDD §7.1): faces in capture order F, R, B, L, U, D, the frames kept
/// for each, the tentative letters shown on the live overlay and the net, and the final
/// state from the core. Holds no cube logic of its own: reading colours is the core's.
@MainActor @Observable
final class ScanModel {
    /// Capture order (TDD §7.1 step 1), independent of the URFDLB serialization order.
    static let order: [FaceLetter] = [.f, .r, .b, .l, .u, .d]
    /// Consecutive usable, steady frames kept for a capture; the core takes their median.
    /// Auto-capture waits for this many (D-019: about a third of a second at 15 frames/s).
    static let framesPerCapture = 5
    /// The Settings switch (TDD §7.1 step 3: a setting to disable auto-capture).
    static let autoCaptureKey = "scan.autoCapture"

    /// Capture by itself once `framesPerCapture` steady frames of a new face are in.
    var autoCapture = true

    private(set) var captured: [FaceLetter: [FrameAnalysis]] = [:]
    /// Tentative letters of each captured face, re-read whenever another centre is known.
    private(set) var capturedLetters: [FaceLetter: [Character]] = [:]
    private(set) var latest: FrameAnalysis?
    /// Tentative letters of the live frame, for the overlay; nil without a grid.
    private(set) var livePreview: FacePreview?
    private var recent: [FrameAnalysis] = []
    private var anchors: [Int: SIMD3<Float>] = [:]

    var step: Int { captured.count }
    var currentFace: FaceLetter? { step < Self.order.count ? Self.order[step] : nil }
    var isComplete: Bool { currentFace == nil }
    var lastCaptured: FaceLetter? { step > 0 ? Self.order[step - 1] : nil }

    /// Frames a new prompt must persist before it replaces the shown one, so a flag that
    /// flickers for a frame does not make the line jump.
    static let promptFrames = 3
    /// The prompt shown; nil before the first frame arrives.
    private(set) var prompt: ScanPrompt?
    private var pendingPrompt: (ScanPrompt, Int)?
    var canCapture: Bool { !isComplete && !recent.isEmpty && latest?.isUsable == true }
    /// The live frame shows a face already captured: auto-capture waits for a new one.
    var showsCapturedFace: Bool { !(livePreview?.sameCentreAs.isEmpty ?? true) }
    /// Auto-capture should take the current face now.
    var shouldAutoCapture: Bool {
        autoCapture && canCapture && recent.count >= Self.framesPerCapture && !showsCapturedFace
    }

    /// The faces captured so far as facelets (URFDLB), "?" for anything not yet captured.
    var netFacelets: String {
        String(FaceLetter.allCases.flatMap { capturedLetters[$0] ?? Array(repeating: FaceEditing.unset, count: 9) })
    }

    func receive(_ analysis: FrameAnalysis) {
        latest = analysis
        update(analysis)
        let next: ScanPrompt
        if !analysis.quality.isEmpty {
            next = ScanPrompt(analysis.quality)
        } else if showsCapturedFace {
            next = .sameFace
        } else if recent.count < 2 {
            next = .unsteady
        } else {
            next = autoCapture ? .hold : .ready
        }
        if prompt == nil || next == prompt {
            prompt = next
            pendingPrompt = nil
        } else {
            let count = pendingPrompt?.0 == next ? pendingPrompt!.1 + 1 : 1
            pendingPrompt = (next, count)
            if count >= Self.promptFrames {
                prompt = next
                pendingPrompt = nil
            }
        }
    }

    /// Keeps the run of usable frames each steady with the one before (D-019), and the live
    /// preview against the centres captured so far.
    private func update(_ analysis: FrameAnalysis) {
        guard let face = currentFace, !analysis.cells.isEmpty else {
            livePreview = nil
            recent.removeAll()
            return
        }
        if analysis.isUsable {
            let steady = recent.last.map { (try? RubikCore.framesStable($0, analysis)) == true } ?? true
            if !steady { recent.removeAll() }
            recent.append(analysis)
            if recent.count > Self.framesPerCapture { recent.removeFirst() }
        } else {
            recent.removeAll()
        }
        livePreview = try? RubikCore.previewFace([analysis], face: face.index, anchors: anchors)
    }

    /// Captures the current face from the last usable frames. False if there are none.
    @discardableResult
    func capture() -> Bool {
        guard let face = currentFace, canCapture else { return false }
        captured[face] = recent
        recent.removeAll()
        livePreview = nil
        reread()
        return true
    }

    /// Discards the last captured face so it is captured again.
    func undoLast() {
        guard let face = lastCaptured else { return }
        captured[face] = nil
        recent.removeAll()
        reread()
    }

    func reset() {
        captured.removeAll()
        recent.removeAll()
        latest = nil
        livePreview = nil
        prompt = nil
        pendingPrompt = nil
        reread()
    }

    /// The scanned cube once every face is captured (TDD §5.1 buildState).
    func buildState() throws -> ScanState {
        let faces = try FaceLetter.allCases.map { face -> FaceCapture in
            guard let frames = captured[face] else { throw RubikCoreError.invalidArgument }
            return FaceCapture(frames: frames)
        }
        return try RubikCore.buildState(faces)
    }

    /// Anchors from every captured face's centre, then each captured face read against them.
    private func reread() {
        var centres: [Int: SIMD3<Float>] = [:]
        for (face, frames) in captured {
            if let preview = try? RubikCore.previewFace(frames, face: face.index) { centres[face.index] = preview.centreLab }
        }
        anchors = centres
        var letters: [FaceLetter: [Character]] = [:]
        for (face, frames) in captured {
            letters[face] = (try? RubikCore.previewFace(frames, face: face.index, anchors: centres))?.letters
        }
        capturedLetters = letters
    }
}
