import CRubikCore

/// A small edit that turns an invalid cube into a legal one (TDD §7.2), and the state it
/// produces. Applying it is a normal user edit; the core never applies one by itself.
public struct GuidedFix: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The sticker at `position` gets colour `color`.
        case recolor(position: Int, color: Character)
        /// The colours at the two positions (first < second) trade places.
        case swap(Int, Int)
        /// The grid of `face` turns `quarterTurns` clockwise as seen from outside.
        case rotateFace(face: Character, quarterTurns: Int)
        /// A kind added to the core after this wrapper was written.
        case unrecognized(Int32)
    }

    public let kind: Kind
    /// Facelet indices whose colour changes, ascending.
    public let changed: [Int]
    /// The state after the edit: legal and solvable.
    public let facelets: String

    init(_ raw: rubik_fix) {
        var raw = raw
        let positions = withUnsafeBytes(of: &raw.positions) { Array($0) }
        let symbol = Character(Unicode.Scalar(raw.symbol))
        switch raw.kind {
        case Int32(RUBIK_FIX_RECOLOR): kind = .recolor(position: Int(positions[0]), color: symbol)
        case Int32(RUBIK_FIX_SWAP): kind = .swap(Int(positions[0]), Int(positions[1]))
        case Int32(RUBIK_FIX_ROTATE_FACE): kind = .rotateFace(face: symbol, quarterTurns: Int(raw.quarter_turns))
        default: kind = .unrecognized(raw.kind)
        }
        changed = withUnsafeBytes(of: &raw.changed) { Array($0.prefix(Int(raw.changed_count))).map(Int.init) }
        facelets = withUnsafeBytes(of: &raw.facelets) { String(decoding: $0, as: UTF8.self) }
    }
}

/// The result of `RubikCore.suggestFixes`.
public struct FixSuggestions: Equatable, Sendable {
    /// At most three, best first.
    public let fixes: [GuidedFix]
    /// Legal candidates found in all.
    public let candidateCount: Int
    /// Candidates sharing the best rank.
    public let tiedCount: Int

    /// True when no suggestion stands out: more candidates share the best rank than can be
    /// shown, so the app shows the flagged areas and offers re-entry instead (TDD §7.2).
    public var isAmbiguous: Bool { tiedCount > Int(RUBIK_MAX_FIXES) }
}

/// A physical correction for a cube that cannot be solved by turning (TDD §7.2).
public struct PhysicalCorrection: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Twist the corner at `corner` (position 0–7, URF…DRB) by a third of a turn.
        case twistCorner(corner: Int, clockwise: Bool)
        /// Flip the edge at `edge` (position 0–11, UR…BR) in place.
        case flipEdge(edge: Int)
        /// Swap the edges at the two positions.
        case swapEdges(Int, Int)
        case unrecognized(Int32)
    }

    public let kind: Kind
    /// Facelets of the piece or pieces involved, to highlight.
    public let positions: [Int]

    public init(kind: Kind, positions: [Int]) {
        self.kind = kind
        self.positions = positions
    }
}

/// The result of `RubikCore.explainUnsolvable`: corrections in order, and the legal state
/// after all of them. Empty when the cube is legal or the failure is a misread instead.
public struct UnsolvableHelp: Equatable, Sendable {
    public let corrections: [PhysicalCorrection]
    public let correctedFacelets: String?
}

extension RubikCore {
    /// Up to three ranked edits that make the invalid `facelets` legal (TDD §7.2).
    /// `confidence` holds 54 per-sticker values in 0…1 from a scan, or nil for manual input.
    public static func suggestFixes(_ facelets: String, confidence: [Float]? = nil) throws -> FixSuggestions {
        if let confidence, confidence.count != Int(RUBIK_FACELET_COUNT) { throw RubikCoreError.invalidArgument }
        var result = rubik_fix_result()
        let bytes = Array(facelets.utf8)
        let status = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                if let confidence {
                    return confidence.withUnsafeBufferPointer {
                        rubik_suggest_fixes(chars.baseAddress, chars.count, $0.baseAddress, &result)
                    }
                }
                return rubik_suggest_fixes(chars.baseAddress, chars.count, nil, &result)
            }
        }
        try RubikCoreError.check(status)
        let count = Int(result.fix_count)
        let fixes = withUnsafeBytes(of: &result.fixes) { raw in
            raw.bindMemory(to: rubik_fix.self).prefix(count).map(GuidedFix.init)
        }
        return FixSuggestions(fixes: fixes, candidateCount: Int(result.candidate_count), tiedCount: Int(result.tied_count))
    }

    /// The physical corrections for a cube that fails only on twist, flip or parity (TDD §7.2).
    public static func explainUnsolvable(_ facelets: String) throws -> UnsolvableHelp {
        var help = rubik_unsolvable_help()
        let bytes = Array(facelets.utf8)
        let status = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                rubik_explain_unsolvable(chars.baseAddress, chars.count, &help)
            }
        }
        try RubikCoreError.check(status)
        let count = Int(help.correction_count)
        let corrections = withUnsafeBytes(of: &help.corrections) { raw in
            raw.bindMemory(to: rubik_correction.self).prefix(count).map { c -> PhysicalCorrection in
                var c = c
                let positions = withUnsafeBytes(of: &c.positions) { Array($0.prefix(Int(c.position_count))).map(Int.init) }
                let kind: PhysicalCorrection.Kind
                switch c.kind {
                case Int32(RUBIK_CORRECTION_TWIST_CORNER):
                    kind = .twistCorner(corner: Int(c.pieces.0), clockwise: c.quarter_turns == 1)
                case Int32(RUBIK_CORRECTION_FLIP_EDGE): kind = .flipEdge(edge: Int(c.pieces.0))
                case Int32(RUBIK_CORRECTION_SWAP_EDGES): kind = .swapEdges(Int(c.pieces.0), Int(c.pieces.1))
                default: kind = .unrecognized(c.kind)
                }
                return PhysicalCorrection(kind: kind, positions: positions)
            }
        }
        let corrected = count == 0 ? nil : withUnsafeBytes(of: &help.facelets) { String(decoding: $0, as: UTF8.self) }
        return UnsolvableHelp(corrections: corrections, correctedFacelets: corrected)
    }
}
