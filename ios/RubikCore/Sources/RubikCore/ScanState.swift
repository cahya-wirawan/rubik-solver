import CRubikCore

/// One captured face for `RubikCore.buildState`: its frame analyses, and the clockwise
/// quarter-turns (as seen from outside) that bring the grid as captured to the face's
/// orientation in TDD §6.
public struct FaceCapture: Sendable {
    public let frames: [FrameAnalysis]
    public let quarterTurns: Int

    public init(frames: [FrameAnalysis], quarterTurns: Int = 0) {
        self.frames = frames
        self.quarterTurns = quarterTurns
    }
}

/// The scanned cube from `RubikCore.buildState` (TDD §5.1, §7.1 step 4). The facelets are not
/// checked for legality: validate them, and pass `confidence` to `suggestFixes`.
public struct ScanState: Equatable, Sendable {
    /// Nearest centre colour per sticker, URFDLB, 54 letters.
    public let facelets: String
    /// Per sticker 0–1; centres 1. Lowest means most likely misread.
    public let confidence: [Float]
    /// The next nearest colour per sticker (a centre's own letter).
    public let runnerUp: [Character]
    /// Stickers too close to two colours or far from all six: confirm or rescan them.
    public let unresolved: [Int]
    /// Stickers per colour, URFDLB.
    public let colourCounts: [Int]
    /// Faces (0–5, URFDLB) whose centre matches another face's: the same face was probably
    /// captured twice. Empty when the six centres are distinct.
    public let duplicateCentreFaces: [Int]
}

extension FrameAnalysis {
    /// What the scan calls read of an analysis: the grid, its corners and cell colours.
    var raw: rubik_frame_analysis {
        var raw = rubik_frame_analysis()
        guard cells.count == Int(RUBIK_GRID_CELLS) else { return raw }
        raw.grid_found = 1
        raw.quality = quality.rawValue
        if corners.count == 4 {
            withUnsafeMutableBytes(of: &raw.corners) { bytes in
                let out = bytes.bindMemory(to: Float.self)
                for (k, point) in corners.enumerated() {
                    out[k * 2] = Float(point.x)
                    out[k * 2 + 1] = Float(point.y)
                }
            }
        }
        withUnsafeMutableBytes(of: &raw.cells) { bytes in
            let out = bytes.bindMemory(to: rubik_cell_sample.self)
            for (k, cell) in cells.enumerated() {
                out[k].lab = (cell.lab.x, cell.lab.y, cell.lab.z)
            }
        }
        return raw
    }
}

extension RubikCore {
    /// Builds the scanned cube from six captured faces in URFDLB order (TDD §5.1 buildState):
    /// combines each face's frames, turns its grid, and gives every sticker the colour of the
    /// nearest centre with a confidence. Never changes a reading to make the cube legal.
    /// - Throws: `RubikCoreError.invalidArgument` unless there are six faces, each with 1–64
    ///   frames of which at least one found a grid, and quarter-turns 0–3.
    public static func buildState(_ faces: [FaceCapture]) throws -> ScanState {
        guard faces.count == 6 else { throw RubikCoreError.invalidArgument }
        let frames = faces.map { $0.frames.map(\.raw) }
        var state = rubik_scan_state()
        // Keep every face's frames alive while the pointers are in use.
        func call(_ index: Int, _ captures: [rubik_face_capture]) -> rubik_status {
            if index == faces.count {
                return captures.withUnsafeBufferPointer { rubik_build_state($0.baseAddress, &state) }
            }
            return frames[index].withUnsafeBufferPointer { buffer in
                call(index + 1, captures + [rubik_face_capture(frames: buffer.baseAddress,
                                                               frame_count: UInt32(clamping: buffer.count),
                                                               quarter_turns: Int32(clamping: faces[index].quarterTurns))])
            }
        }
        try RubikCoreError.check(call(0, []))
        let count = Int(RUBIK_FACELET_COUNT)
        let facelets = withUnsafeBytes(of: &state.facelets) { String(decoding: $0.prefix(count), as: UTF8.self) }
        let runnerUp = withUnsafeBytes(of: &state.runner_up) { $0.prefix(count).map { Character(UnicodeScalar($0)) } }
        let confidence = withUnsafeBytes(of: &state.confidence) { Array($0.bindMemory(to: Float.self).prefix(count)) }
        let hints = withUnsafeBytes(of: &state.hints) { Array($0.bindMemory(to: Int32.self).prefix(count)) }
        let counts = withUnsafeBytes(of: &state.colour_counts) { $0.bindMemory(to: UInt32.self).map(Int.init) }
        return ScanState(facelets: facelets, confidence: confidence, runnerUp: runnerUp,
                         unresolved: hints.indices.filter { hints[$0] & Int32(RUBIK_STICKER_UNRESOLVED) != 0 },
                         colourCounts: counts,
                         duplicateCentreFaces: (0..<6).filter { state.similar_centres & (1 << UInt32($0)) != 0 })
    }
}

/// Whether a captured centre has the colour its face has in the default scheme (D-021).
public struct CentreCheck: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        case ok, unsure, wrong
        case unrecognized(Int32)

        init(rawValue: Int32) {
            switch rawValue {
            case Int32(RUBIK_CENTRE_OK): self = .ok
            case Int32(RUBIK_CENTRE_UNSURE): self = .unsure
            case Int32(RUBIK_CENTRE_WRONG): self = .wrong
            default: self = .unrecognized(rawValue)
            }
        }
    }

    public let verdict: Verdict
    /// For `.wrong`: the face (0–5, URFDLB) whose default colour the centre has.
    public let looksLike: Int?

    public init(verdict: Verdict, looksLike: Int?) {
        self.verdict = verdict
        self.looksLike = looksLike
    }
}

/// A tentative reading of one face while scanning (`RubikCore.previewFace`).
public struct FacePreview: Equatable, Sendable {
    /// Nine face letters row-major as captured, or "?" where no known centre is close enough.
    public let letters: [Character]
    /// Per cell 0–1; 0 for "?".
    public let confidence: [Float]
    /// The face's combined centre sample (CIELAB): its anchor once it is captured.
    public let centreLab: SIMD3<Float>
    /// Captured faces (0–5, URFDLB) whose centre this face's centre matches: the same face
    /// shown again.
    public let sameCentreAs: [Int]
}

extension RubikCore {
    /// Reads one face tentatively against the centres captured so far (TDD §7.1 step 4).
    /// - Parameters:
    ///   - frames: the face's analyses; at least one with a grid.
    ///   - face: which face it is, 0–5 in URFDLB order.
    ///   - anchors: centre samples of captured faces, by face index 0–5.
    /// - Throws: `RubikCoreError.invalidArgument` without a usable frame, for more than 64
    ///   frames, or for a face index outside 0–5.
    public static func previewFace(_ frames: [FrameAnalysis], face: Int,
                                   anchors: [Int: SIMD3<Float>] = [:]) throws -> FacePreview {
        guard (0..<6).contains(face), anchors.keys.allSatisfy({ (0..<6).contains($0) }) else {
            throw RubikCoreError.invalidArgument
        }
        var table = [Float](repeating: 0, count: 18)
        var known: UInt32 = 0
        for (k, lab) in anchors {
            table[k * 3] = lab.x
            table[k * 3 + 1] = lab.y
            table[k * 3 + 2] = lab.z
            known |= 1 << UInt32(k)
        }
        let raw = frames.map(\.raw)
        var out = rubik_face_preview()
        let status = raw.withUnsafeBufferPointer { buffer in
            table.withUnsafeBufferPointer { values in
                values.baseAddress!.withMemoryRebound(to: (Float, Float, Float).self, capacity: 6) { anchorRows in
                    var capture = rubik_face_capture(frames: buffer.baseAddress, frame_count: UInt32(clamping: buffer.count),
                                                     quarter_turns: 0)
                    return rubik_preview_face(&capture, Int32(face), anchorRows, known, &out)
                }
            }
        }
        try RubikCoreError.check(status)
        let letters = withUnsafeBytes(of: &out.letters) { $0.map { Character(UnicodeScalar($0)) } }
        let confidence = withUnsafeBytes(of: &out.confidence) { Array($0.bindMemory(to: Float.self)) }
        return FacePreview(letters: letters, confidence: confidence,
                           centreLab: SIMD3(out.centre_lab.0, out.centre_lab.1, out.centre_lab.2),
                           sameCentreAs: (0..<6).filter { out.same_centre_as & (1 << UInt32($0)) != 0 })
    }

    /// Whether a centre sample has face `face`'s colour in the default scheme (D-021), given
    /// the centres captured so far (URFDLB index → CIELAB). A hint for the scan screen.
    public static func checkCentre(_ centre: SIMD3<Float>, face: Int,
                                   anchors: [Int: SIMD3<Float>] = [:]) throws -> CentreCheck {
        guard (0..<6).contains(face), anchors.keys.allSatisfy({ (0..<6).contains($0) }) else {
            throw RubikCoreError.invalidArgument
        }
        var table = [Float](repeating: 0, count: 18)
        var known: UInt32 = 0
        for (k, lab) in anchors {
            table[k * 3] = lab.x
            table[k * 3 + 1] = lab.y
            table[k * 3 + 2] = lab.z
            known |= 1 << UInt32(k)
        }
        let sample = [centre.x, centre.y, centre.z]
        var out = rubik_centre_check()
        let status = sample.withUnsafeBufferPointer { centreValues in
            table.withUnsafeBufferPointer { values in
                values.baseAddress!.withMemoryRebound(to: (Float, Float, Float).self, capacity: 6) { anchorRows in
                    rubik_check_centre(centreValues.baseAddress, Int32(face), anchorRows, known, &out)
                }
            }
        }
        try RubikCoreError.check(status)
        return CentreCheck(verdict: CentreCheck.Verdict(rawValue: out.verdict),
                           looksLike: out.verdict == RUBIK_CENTRE_WRONG ? Int(out.looks_like) : nil)
    }

    /// Whether `current` shows the same face as `previous`, held steady (TDD §7.1 step 3,
    /// D-019): both found a grid, and corners and cell colours moved less than the limits.
    public static func framesStable(_ previous: FrameAnalysis, _ current: FrameAnalysis) throws -> Bool {
        var a = previous.raw, b = current.raw
        var stable: Int32 = 0
        try RubikCoreError.check(rubik_frames_stable(&a, &b, &stable))
        return stable != 0
    }
}
