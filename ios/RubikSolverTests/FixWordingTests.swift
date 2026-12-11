import Foundation
import RubikCore
import Testing

@testable import RubikSolver

private let solved = FaceLetter.solvedFacelets

@Test func locationsNameFaceRowAndColumn() {
    #expect(FixWording.location(0) == "Top face, row 1, column 1")
    #expect(FixWording.location(23) == "Front face, row 2, column 3")
    #expect(FixWording.location(53) == "Back face, row 3, column 3")
}

@Test func aRecolourNamesBothColours() throws {
    let input = "R" + solved.dropFirst()
    let fix = try #require(try RubikCore.suggestFixes(input).fixes.first)
    #expect(FixWording.text(for: fix, in: input) == "Change the Red sticker at Top face, row 1, column 1 to White")
}

@Test func aRotationNamesTheFaceAndTheTurn() throws {
    var chars = Array("DRLUUBFBRBLURRLRUBLRDDFDLFUFUFFDBRDUBRUFLLFDDBFLUBLRBD")  // a legal scramble
    // Turn the Front grid clockwise; the fix turns it back counterclockwise.
    let grid = Array(chars[18..<27])
    for r in 0..<3 { for c in 0..<3 { chars[18 + 3 * r + c] = grid[3 * (2 - c) + r] } }
    let input = String(chars)
    let fixes = try RubikCore.suggestFixes(input).fixes
    let rotation = try #require(fixes.first { if case .rotateFace = $0.kind { return true } else { return false } })
    #expect(FixWording.text(for: rotation, in: input) == "Turn the colours of the Front face a quarter turn counterclockwise")
}

@Test func correctionsNameThePieceByItsCentres() {
    #expect(FixWording.text(for: PhysicalCorrection(kind: .flipEdge(edge: 1), positions: []))
        == "Flip the edge between the White and Green centres in place.")
    #expect(FixWording.text(for: PhysicalCorrection(kind: .twistCorner(corner: 0, clockwise: false), positions: []))
        == "Twist the corner between the White, Red and Green centres a third of a turn counterclockwise, looking at that corner.")
    #expect(FixWording.text(for: PhysicalCorrection(kind: .swapEdges(1, 0), positions: []))
        == "Swap the edge between the White and Green centres with the edge between the White and Red centres.")
}
