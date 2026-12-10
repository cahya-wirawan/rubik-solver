import RubikCore

/// Cube states for display, computed by the core (no cube logic in the app).
enum CubeMath {
    /// The state after the first `count` of `moves` (notation) from `start`; nil if the core
    /// rejects either.
    static func state(from start: String, moves: [String], count: Int) -> String? {
        let prefix = moves.prefix(max(0, min(count, moves.count))).joined(separator: " ")
        guard case .moves(let parsed)? = try? RubikCore.parseMoves(prefix) else { return nil }
        return try? RubikCore.applyMoves(parsed, to: start)
    }

    /// The demo cube (TDD §2.2): a fixed scramble applied to the solved state.
    static let demoScramble = "R U2 F' L D B2 R' U F2 D' L2 B U' R2 F D L'"
    static var demoFacelets: String {
        state(from: FaceLetter.solvedFacelets, moves: demoScramble.split(separator: " ").map(String.init),
              count: .max) ?? FaceLetter.solvedFacelets
    }
}
