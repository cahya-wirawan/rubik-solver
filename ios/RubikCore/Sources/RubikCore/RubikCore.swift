import CRubikCore

/// Swift entry point to the C++ core. All cube logic lives in the core; this layer only
/// translates between Swift types and the C interface in `core/include/rubik/rubik.h`.
public enum RubikCore {
    /// The core's C API version, "MAJOR.MINOR.PATCH".
    public static var apiVersion: String {
        String(cString: rubik_api_version_string())
    }

    /// Validates 54 facelets in URFDLB order (TDD §6). An empty list means the state is legal
    /// and solvable. The core stops at the first of its four steps that finds a failure.
    public static func validate(_ facelets: String) throws -> [ValidationFailure] {
        var result = rubik_validation()
        let bytes = Array(facelets.utf8)
        let status = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                rubik_validate(chars.baseAddress, chars.count, &result)  // NULL is allowed when count is 0
            }
        }
        try RubikCoreError.check(status)
        return ValidationFailure.list(from: &result)
    }
}

/// Failures of a core call itself (its `rubik_status`), as opposed to findings about the cube.
public enum RubikCoreError: Error, Equatable, Sendable {
    /// A pointer or value the core rejects, e.g. a move with 4 quarter turns.
    case invalidArgument
    case notImplemented
    /// Unexpected failure inside the core; treat as a bug.
    case internalError
    /// A grammar or format version the linked core does not support.
    case unsupportedVersion
    /// The facelets are not a legal, solvable cube; `RubikCore.validate` says why.
    case invalidState
    /// A status added to the core after this wrapper was written.
    case unrecognizedStatus(Int32)

    /// Throws the error for a non-OK status. Every `rubik_status` maps here (S1-08).
    static func check(_ status: rubik_status) throws {
        switch status {
        case Int32(RUBIK_STATUS_OK): return
        case Int32(RUBIK_STATUS_INVALID_ARGUMENT): throw RubikCoreError.invalidArgument
        case Int32(RUBIK_STATUS_NOT_IMPLEMENTED): throw RubikCoreError.notImplemented
        case Int32(RUBIK_STATUS_INTERNAL_ERROR): throw RubikCoreError.internalError
        case Int32(RUBIK_STATUS_UNSUPPORTED_VERSION): throw RubikCoreError.unsupportedVersion
        case Int32(RUBIK_STATUS_INVALID_STATE): throw RubikCoreError.invalidState
        default: throw RubikCoreError.unrecognizedStatus(status)
        }
    }
}

/// One structured finding from validation. Positions are facelet indices 0–53.
public struct ValidationFailure: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case wrongLength
        case unknownSticker
        case wrongCenter
        case colorCount
        case unknownPiece
        case duplicatePiece
        case edgeFlip
        case cornerTwist
        case parity
        /// A kind added to the core after this wrapper was written.
        case unrecognized(Int32)

        init(_ raw: Int32) {
            switch raw {
            case Int32(RUBIK_FAILURE_WRONG_LENGTH): self = .wrongLength
            case Int32(RUBIK_FAILURE_UNKNOWN_STICKER): self = .unknownSticker
            case Int32(RUBIK_FAILURE_WRONG_CENTER): self = .wrongCenter
            case Int32(RUBIK_FAILURE_COLOR_COUNT): self = .colorCount
            case Int32(RUBIK_FAILURE_UNKNOWN_PIECE): self = .unknownPiece
            case Int32(RUBIK_FAILURE_DUPLICATE_PIECE): self = .duplicatePiece
            case Int32(RUBIK_FAILURE_EDGE_FLIP): self = .edgeFlip
            case Int32(RUBIK_FAILURE_CORNER_TWIST): self = .cornerTwist
            case Int32(RUBIK_FAILURE_PARITY): self = .parity
            default: self = .unrecognized(raw)
            }
        }
    }

    public let kind: Kind
    /// The face letter the failure is about ("U", "R", …), if any.
    public let symbol: Character?
    /// Kind-specific number: the input length for `wrongLength`, the colour's count for
    /// `colorCount`; 0 if unused.
    public let count: Int
    public let positions: [Int]

    public init(kind: Kind, symbol: Character?, count: Int, positions: [Int]) {
        self.kind = kind
        self.symbol = symbol
        self.count = count
        self.positions = positions
    }

    static func list(from result: inout rubik_validation) -> [ValidationFailure] {
        let count = Int(result.failure_count)
        return withUnsafeBytes(of: &result.failures) { raw in
            let failures = raw.bindMemory(to: rubik_failure.self)
            return failures.prefix(count).map { f in
                var f = f
                let positions = withUnsafeBytes(of: &f.positions) { Array($0.prefix(Int(f.position_count))) }
                return ValidationFailure(
                    kind: Kind(f.kind),
                    symbol: f.symbol == 0 ? nil : Character(Unicode.Scalar(f.symbol)),
                    count: Int(f.count),
                    positions: positions.map(Int.init)
                )
            }
        }
    }
}
