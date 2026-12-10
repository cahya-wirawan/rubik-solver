import RubikCore
import Testing

@testable import RubikSolver

// S1-17: sentence, notation and replay agree for all 18 moves. Each direction is turned into a
// prediction in the front-facing user's terms (where the stickers of the turned layer go) and
// checked against the core's replay from the solved cube.

private let solved = FaceLetter.solvedFacelets

private func replay(_ token: String) throws -> String {
    guard case .moves(let moves) = try RubikCore.parseMoves(token) else { throw CancellationError() }
    return try RubikCore.applyMoves(moves, to: solved)
}

private func stickers(_ facelets: String, _ positions: [Int]) -> String {
    String(positions.map { Array(facelets)[$0] })
}

/// Face offsets in URFDLB order; rows and columns as seen from outside each face.
private let u = 0, r = 9, f = 18, d = 27, l = 36, b = 45
private func column(_ face: Int, _ c: Int) -> [Int] { [face + c, face + 3 + c, face + 6 + c] }
private func row(_ face: Int, _ rr: Int) -> [Int] { [face + 3 * rr, face + 3 * rr + 1, face + 3 * rr + 2] }

/// Where the moved stickers end up, in front-view terms, for a quarter turn.
private func expectation(_ instruction: MoveInstruction) -> (positions: [Int], from: Character)? {
    switch (instruction.face, instruction.direction) {
    // Side layers: the front stickers of the layer move up/down/left/right.
    case (.r, .up): return (column(u, 2), "F")
    case (.r, .down): return (column(d, 2), "F")
    case (.l, .up): return (column(u, 0), "F")
    case (.l, .down): return (column(d, 0), "F")
    case (.u, .left): return (row(l, 0), "F")
    case (.u, .right): return (row(r, 0), "F")
    case (.d, .left): return (row(l, 2), "F")
    case (.d, .right): return (row(r, 2), "F")
    // Front and back layers, seen from the front: the top stickers of the layer go right
    // (clockwise) or left (counterclockwise).
    case (.f, .clockwise): return (column(r, 0), "U")
    case (.f, .counterclockwise): return (column(l, 2), "U")
    case (.b, .clockwise): return (column(r, 2), "U")
    case (.b, .counterclockwise): return (column(l, 0), "U")
    default: return nil
    }
}

@Test func thereAreEighteenDistinctInstructions() {
    let all = MoveInstruction.all
    #expect(all.count == 18)
    #expect(Set(all.map(\.notation)).count == 18)
    #expect(Set(all.map { "\($0.face)\($0.direction)" }).count == 18)
}

@Test(arguments: MoveInstruction.all)
func sentenceNotationAndReplayAgree(_ instruction: MoveInstruction) throws {
    // Notation round-trips through the core.
    #expect(MoveInstruction(instruction.notation) == instruction)
    let after = try replay(instruction.notation)
    #expect(after != solved)

    if instruction.direction == .twice {
        let quarter = String(instruction.face.rawValue)
        #expect(after == (try replay("\(quarter) \(quarter)")))
        #expect(after == (try replay("\(quarter)' \(quarter)'")))
    } else {
        let (positions, from) = try #require(expectation(instruction))
        #expect(stickers(after, positions) == String(repeating: from, count: 3),
                "\(instruction.notation) should move the \(from) stickers to \(positions)")
    }

    // The sentence names the face's colour (TDD §4) and is not the notation.
    let sentence = String(localized: instruction.sentence)
    #expect(sentence.contains(String(localized: instruction.face.colorName)))
    #expect(sentence != instruction.notation)
}

@Test func sentencesAreDistinctPerMove() {
    let sentences = MoveInstruction.all.map { String(localized: $0.sentence) }
    #expect(Set(sentences).count == 18)
}

// S1-19: the glyph overlay setting applies unless a view insists on glyphs.
@Test func glyphOverlayFollowsTheSettingUnlessForced() {
    #expect(GlyphOverlay.defaultValue)
    #expect(GlyphOverlay.shows(explicit: nil, setting: true))
    #expect(!GlyphOverlay.shows(explicit: nil, setting: false))
    #expect(GlyphOverlay.shows(explicit: true, setting: false))
    #expect(!GlyphOverlay.shows(explicit: false, setting: true))
}
