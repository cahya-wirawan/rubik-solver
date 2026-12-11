import Testing

@testable import RubikCore

private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

private func swapped(_ s: String, _ a: Int, _ b: Int) -> String {
    var chars = Array(s)
    chars.swapAt(a, b)
    return String(chars)
}

@Test func aRecolourCrossesTheBridge() throws {
    let suggestions = try RubikCore.suggestFixes("R" + solved.dropFirst())
    #expect(suggestions.fixes.count == 1)
    #expect(suggestions.fixes[0].kind == .recolor(position: 0, color: "U"))
    #expect(suggestions.fixes[0].changed == [0])
    #expect(suggestions.fixes[0].facelets == solved)
    #expect(!suggestions.isAmbiguous)
}

@Test func aSwapAndItsChangedStickers() throws {
    let suggestions = try RubikCore.suggestFixes(swapped(solved, 1, 37))
    #expect(suggestions.fixes.first?.kind == .swap(1, 37))
    #expect(suggestions.fixes.first?.changed == [1, 37])
    for fix in suggestions.fixes { #expect(try RubikCore.validate(fix.facelets).isEmpty) }
}

@Test func confidencePutsTheUncertainStickerFirst() throws {
    var confidence = [Float](repeating: 0.9, count: 54)
    confidence[37] = 0.1
    confidence[1] = 0.1
    let suggestions = try RubikCore.suggestFixes(swapped(solved, 1, 37), confidence: confidence)
    #expect(suggestions.fixes.first?.facelets == solved)
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.suggestFixes(solved, confidence: [0.5]) }
}

@Test func aFlippedEdgeIsAmbiguous() throws {
    #expect(try RubikCore.suggestFixes(swapped(solved, 5, 10)).isAmbiguous)
    #expect(try RubikCore.suggestFixes(solved).fixes.isEmpty)
}

@Test func theAssistantExplainsAFlippedEdge() throws {
    let help = try RubikCore.explainUnsolvable(swapped(solved, 7, 19))
    #expect(help.corrections == [PhysicalCorrection(kind: .flipEdge(edge: 1), positions: [7, 19])])
    #expect(help.correctedFacelets == solved)
    #expect(try RubikCore.explainUnsolvable(solved).corrections.isEmpty)
    #expect(try RubikCore.explainUnsolvable(solved).correctedFacelets == nil)
}
