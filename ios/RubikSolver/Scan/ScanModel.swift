import Foundation
import Observation
import RubikCore

/// The one-line prompt for a camera frame (TDD §2.3 Scan: low light, glare, blur and framing
/// each have a prompt). A frame with several problems shows the one to fix first: light,
/// then steadiness, then reflections, then framing.
enum ScanPrompt: CaseIterable, Equatable {
    case lowLight, blur, glare, noGrid, clipped, tooSmall, skewed, ready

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
    /// Consecutive usable frames kept for a capture; the core takes their median.
    static let framesPerCapture = 5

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

    /// The faces captured so far as facelets (URFDLB), "?" for anything not yet captured.
    var netFacelets: String {
        String(FaceLetter.allCases.flatMap { capturedLetters[$0] ?? Array(repeating: FaceEditing.unset, count: 9) })
    }

    func receive(_ analysis: FrameAnalysis) {
        latest = analysis
        let next = ScanPrompt(analysis.quality)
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
        guard let face = currentFace, !analysis.cells.isEmpty else {
            livePreview = nil
            recent.removeAll()
            return
        }
        if analysis.isUsable {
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
