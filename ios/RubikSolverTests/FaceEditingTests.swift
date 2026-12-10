import RubikCore
import Testing

@testable import RubikSolver

// S1-13: the face editor's editing helpers.

private let solved = FaceLetter.solvedFacelets

@Test func blankDraftHasOnlyTheCentres() {
    let blank = FaceEditing.blank
    #expect(blank.count == 54)
    #expect(FaceEditing.unsetCount(blank) == 48)
    for face in FaceLetter.allCases {
        #expect(Array(blank)[face.index * 9 + 4] == face.rawValue)
    }
}

@Test func settingAStickerNeverChangesACentre() {
    #expect(FaceEditing.setting(solved, at: 4, to: "R") == solved)
    let edited = FaceEditing.setting(solved, at: 0, to: "R")
    #expect(Array(edited)[0] == "R")
    #expect(FaceEditing.counts(edited)[.r] == 10)
    #expect(FaceEditing.counts(edited)[.u] == 8)
}

@Test func everyStickerIndexIsEditable() throws {
    var facelets = FaceEditing.blank
    for index in 0..<54 where !FaceEditing.isCenter(index) {
        facelets = FaceEditing.setting(facelets, at: index, to: Array(solved)[index])
    }
    #expect(facelets == solved)
    #expect(try RubikCore.validate(facelets).isEmpty)
}

@Test func rotatingAFaceFourTimesIsIdentityAndOnceIsClockwise() {
    var f = Array(solved)
    for i in 0..<9 { f[i] = Character(String(i)) }  // label the U face's stickers 0...8
    let labelled = String(f)
    let once = Array(FaceEditing.rotatingClockwise(labelled, face: .u))
    // Clockwise: the left column (6, 3, 0 read upwards) becomes the top row.
    #expect(String(once[0..<9]) == "630741852")
    #expect(String(once[9...]) == String(f[9...]), "other faces untouched")
    var four = labelled
    for _ in 0..<4 { four = FaceEditing.rotatingClockwise(four, face: .u) }
    #expect(four == labelled)
}

@Test func clearingAFaceKeepsItsCentre() {
    let cleared = FaceEditing.clearing(solved, face: .f)
    #expect(FaceEditing.unsetCount(cleared) == 8)
    #expect(Array(cleared)[FaceLetter.f.index * 9 + 4] == "F")
}

@Test func stickersOfAFaceAreItsNineLetters() {
    #expect(solved.stickers(of: .r) == Array(repeating: "R", count: 9))
    #expect("UU".stickers(of: .u).count == 9)
}
