import CRubikCore

/// A face of the cube, in facelet order (TDD §6).
public enum Face: Int32, CaseIterable, Sendable {
    case u = 0, r, f, d, l, b

    /// "U", "R", "F", "D", "L" or "B".
    public var letter: Character { Array("URFDLB")[Int(rawValue)] }
}

/// One outer face turn: `quarterTurns` clockwise as seen from outside the face (1, 2 or 3).
/// The core rejects other values with `RubikCoreError.invalidArgument`.
public struct Move: Hashable, Sendable, CustomStringConvertible {
    public let face: Face
    public let quarterTurns: Int

    public init(face: Face, quarterTurns: Int) {
        self.face = face
        self.quarterTurns = quarterTurns
    }

    /// Notation: R, R2, R'.
    public var description: String {
        String(face.letter) + (quarterTurns == 2 ? "2" : quarterTurns == 3 ? "'" : "")
    }

    init(_ raw: rubik_move) throws {
        guard let face = Face(rawValue: raw.face) else { throw RubikCoreError.internalError }
        self.init(face: face, quarterTurns: Int(raw.quarter_turns))
    }

    var raw: rubik_move { rubik_move(face: face.rawValue, quarter_turns: Int32(clamping: quarterTurns)) }

    static func list<T>(_ tuple: inout T, count: Int) throws -> [Move] {
        try withUnsafeBytes(of: &tuple) { raw in
            try raw.bindMemory(to: rubik_move.self).prefix(count).map(Move.init)
        }
    }
}

/// Why move notation was rejected (grammar version 1, TDD §6).
public struct NotationRejection: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case unknownToken
        case invalidTurn
        case wideMove
        case sliceMove
        case rotation
        case tooManyTokens
        /// A reason added to the core after this wrapper was written.
        case unrecognized(Int32)

        init(_ raw: rubik_parse_error) {
            switch raw {
            case Int32(RUBIK_PARSE_UNKNOWN_TOKEN): self = .unknownToken
            case Int32(RUBIK_PARSE_INVALID_TURN): self = .invalidTurn
            case Int32(RUBIK_PARSE_WIDE_MOVE): self = .wideMove
            case Int32(RUBIK_PARSE_SLICE_MOVE): self = .sliceMove
            case Int32(RUBIK_PARSE_ROTATION): self = .rotation
            case Int32(RUBIK_PARSE_TOO_MANY_TOKENS): self = .tooManyTokens
            default: self = .unrecognized(raw)
            }
        }
    }

    public let reason: Reason
    /// 0-based index of the rejected token.
    public let tokenIndex: Int
    /// The rejected token as written, for the error message.
    public let token: String
    /// Byte offset and length of the token in the UTF-8 text, to mark it and to keep the
    /// valid prefix before it.
    public let byteOffset: Int
    public let byteLength: Int

    public init(reason: Reason, tokenIndex: Int, token: String, byteOffset: Int = 0, byteLength: Int = 0) {
        self.reason = reason
        self.tokenIndex = tokenIndex
        self.token = token
        self.byteOffset = byteOffset
        self.byteLength = byteLength
    }

    /// The text before the rejected token.
    public func validPrefix(of text: String) -> String {
        let bytes = Array(text.utf8)
        return String(decoding: bytes.prefix(min(byteOffset, bytes.count)), as: UTF8.self)
    }
}

/// Result of parsing notation: the moves, or why the first bad token was rejected.
public enum ParsedMoves: Equatable, Sendable {
    case moves([Move])
    case rejected(NotationRejection)
}

extension RubikCore {
    /// Notation grammar version this wrapper asks for by default.
    public static let notationGrammarVersion = Int(RUBIK_NOTATION_GRAMMAR_VERSION)

    /// Parses move notation (TDD §6). A rejected token is a result, not an error; the call
    /// throws only for a core failure, such as an unsupported grammar version.
    public static func parseMoves(_ text: String, grammarVersion: Int = notationGrammarVersion) throws -> ParsedMoves {
        var result = rubik_parse_result()
        let bytes = Array(text.utf8)
        let status = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                rubik_parse_moves(chars.baseAddress, chars.count, Int32(clamping: grammarVersion), &result)
            }
        }
        try RubikCoreError.check(status)
        if result.error != Int32(RUBIK_PARSE_OK) {
            let start = Int(result.error_offset)
            let end = min(bytes.count, start + Int(result.error_length))
            return .rejected(NotationRejection(
                reason: NotationRejection.Reason(result.error),
                tokenIndex: Int(result.error_token_index),
                token: String(decoding: bytes[min(start, end)..<end], as: UTF8.self),
                byteOffset: min(start, bytes.count), byteLength: end - min(start, end)))
        }
        return .moves(try Move.list(&result.moves, count: Int(result.move_count)))
    }

    /// Applies `moves` to the legal state `facelets` and returns the new facelets. Throws
    /// `invalidState` if `facelets` is not a legal, solvable cube.
    public static func applyMoves(_ moves: [Move], to facelets: String) throws -> String {
        let raw = moves.map(\.raw)
        let bytes = Array(facelets.utf8)
        var out = [CChar](repeating: 0, count: Int(RUBIK_FACELET_COUNT))
        let status = bytes.withUnsafeBufferPointer { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                raw.withUnsafeBufferPointer { movesBuffer in
                    out.withUnsafeMutableBufferPointer { outBuffer in
                        rubik_apply_moves(chars.baseAddress, chars.count, movesBuffer.baseAddress,
                                          UInt32(movesBuffer.count), outBuffer.baseAddress)
                    }
                }
            }
        }
        try RubikCoreError.check(status)
        return String(decoding: out.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
