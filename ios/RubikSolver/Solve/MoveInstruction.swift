import Foundation
import RubikCore

/// How one move reads to someone holding the cube with the grip shown (U on top, F in front):
/// the face, which way it goes, a sentence and the notation token (TDD §4, §8). Directions
/// are what the front-facing user sees; the agreement with replay is pinned by
/// `MoveInstructionTests`.
struct MoveInstruction: Equatable, Sendable {
    enum Direction: Equatable, CaseIterable, Sendable {
        case up, down, left, right, clockwise, counterclockwise, twice

        /// SF Symbol for the direction arrow.
        var symbol: String {
            switch self {
            case .up: return "arrow.up"
            case .down: return "arrow.down"
            case .left: return "arrow.left"
            case .right: return "arrow.right"
            case .clockwise: return "arrow.clockwise"
            case .counterclockwise: return "arrow.counterclockwise"
            case .twice: return "arrow.triangle.2.circlepath"
            }
        }
    }

    let face: FaceLetter
    let direction: Direction
    /// Notation, never localized (TDD §4).
    let notation: String

    /// The instruction for a notation token, read by the core; nil if the core rejects it.
    init?(_ token: String) {
        guard case .moves(let moves)? = try? RubikCore.parseMoves(token), moves.count == 1 else { return nil }
        self.init(moves[0])
    }

    init?(_ move: Move) {
        guard let face = FaceLetter(rawValue: move.face.letter) else { return nil }
        self.face = face
        notation = move.description
        direction = Self.direction(face: face, quarterTurns: move.quarterTurns)
    }

    /// Clockwise as seen from outside each face, translated to the front view.
    private static func direction(face: FaceLetter, quarterTurns: Int) -> Direction {
        if quarterTurns == 2 { return .twice }
        let clockwise = quarterTurns == 1
        switch face {
        case .r: return clockwise ? .up : .down
        case .l: return clockwise ? .down : .up
        case .u: return clockwise ? .left : .right
        case .d: return clockwise ? .right : .left
        case .f: return clockwise ? .clockwise : .counterclockwise
        case .b: return clockwise ? .counterclockwise : .clockwise  // as seen from the front
        }
    }

    var sentence: LocalizedStringResource {
        let colour = String(localized: face.colorName)
        switch (face, direction) {
        case (.r, .up): return Strings.moveRightUp(colour)
        case (.r, .down): return Strings.moveRightDown(colour)
        case (.r, _): return Strings.moveRightTwice(colour)
        case (.l, .up): return Strings.moveLeftUp(colour)
        case (.l, .down): return Strings.moveLeftDown(colour)
        case (.l, _): return Strings.moveLeftTwice(colour)
        case (.u, .left): return Strings.moveTopLeft(colour)
        case (.u, .right): return Strings.moveTopRight(colour)
        case (.u, _): return Strings.moveTopTwice(colour)
        case (.d, .left): return Strings.moveBottomLeft(colour)
        case (.d, .right): return Strings.moveBottomRight(colour)
        case (.d, _): return Strings.moveBottomTwice(colour)
        case (.f, .clockwise): return Strings.moveFrontClockwise(colour)
        case (.f, .counterclockwise): return Strings.moveFrontCounterclockwise(colour)
        case (.f, _): return Strings.moveFrontTwice(colour)
        case (.b, .clockwise): return Strings.moveBackClockwise(colour)
        case (.b, .counterclockwise): return Strings.moveBackCounterclockwise(colour)
        case (.b, _): return Strings.moveBackTwice(colour)
        }
    }

    /// All 18 moves in face order U R F D L B, each as X, X2, X'.
    static var all: [MoveInstruction] {
        Face.allCases.flatMap { face in
            [1, 2, 3].compactMap { MoveInstruction(Move(face: face, quarterTurns: $0)) }
        }
    }
}

/// How the player writes moves (TDD §4). Sentences are the default for new users.
enum InstructionStyle: String, CaseIterable {
    case sentences, notation

    static let key = "player.style"

    var title: LocalizedStringResource {
        self == .sentences ? Strings.playerStyleSentences : Strings.playerStyleNotation
    }
}
