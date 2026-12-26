import CRubikCore
import CoreGraphics
import Testing

@testable import RubikCore

// S3-04: the Swift bridge of rubik_build_state. The core tests cover the development
// recordings and the seeded-misread target; these cover the mapping both ways.

private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

/// Typical CIELAB of the default colours (U white, R red, F green, D yellow, L orange, B blue).
private let palette: [Character: SIMD3<Float>] = [
    "U": [92, 0, 2], "R": [45, 62, 40], "F": [58, -52, 30],
    "D": [86, -6, 78], "L": [64, 42, 66], "B": [38, 12, -55],
]

private func frame(_ letters: some Collection<Character>, override: [Int: SIMD3<Float>] = [:]) -> FrameAnalysis {
    var raw = rubik_frame_analysis()
    raw.grid_found = 1
    withUnsafeMutableBytes(of: &raw.cells) { bytes in
        let cells = bytes.bindMemory(to: rubik_cell_sample.self)
        for (k, letter) in letters.enumerated() {
            let lab = override[k] ?? palette[letter]!
            cells[k].lab = (lab.x, lab.y, lab.z)
        }
    }
    return FrameAnalysis(raw)
}

private func faces(_ facelets: String, override: [Int: SIMD3<Float>] = [:]) -> [FaceCapture] {
    let letters = Array(facelets)
    return (0..<6).map { f in
        let mine = override.filter { $0.key / 9 == f }.reduce(into: [Int: SIMD3<Float>]()) { $0[$1.key % 9] = $1.value }
        return FaceCapture(frames: [frame(letters[f * 9..<f * 9 + 9], override: mine)])
    }
}

@Test func aSolvedScanReadsSolved() throws {
    let state = try RubikCore.buildState(faces(solved))
    #expect(state.facelets == solved)
    #expect(state.unresolved.isEmpty)
    #expect(state.colourCounts == [9, 9, 9, 9, 9, 9])
    #expect(state.duplicateCentreFaces.isEmpty)
    #expect(state.confidence.count == 54 && state.confidence[4] == 1)
    #expect(state.runnerUp[4] == "U" && state.runnerUp[0] != "U")
}

@Test func quarterTurnsRotateAFaceGrid() throws {
    // F captured a quarter turn anticlockwise: its top-left sticker reads bottom-left.
    var captured = faces(solved, override: [18: palette["D"]!])   // F1 yellow, as marked
    var turned = Array(captured[2].frames[0].cells.map(\.lab))
    turned = (0..<9).map { k in turned[(k % 3) * 3 + (2 - k / 3)] }
    var raw = rubik_frame_analysis()
    raw.grid_found = 1
    withUnsafeMutableBytes(of: &raw.cells) { bytes in
        let cells = bytes.bindMemory(to: rubik_cell_sample.self)
        for k in 0..<9 { cells[k].lab = (turned[k].x, turned[k].y, turned[k].z) }
    }
    captured[2] = FaceCapture(frames: [FrameAnalysis(raw)], quarterTurns: 1)
    let state = try RubikCore.buildState(captured)
    #expect(Array(state.facelets)[18] == "D")
}

@Test func aMisreadStickerIsTheTopFix() throws {
    // R's sticker 9 sampled between red and orange, nearer orange: read as L, low confidence.
    let state = try RubikCore.buildState(faces(solved, override: [9: [56, 51, 54]]))
    #expect(Array(state.facelets)[9] == "L")
    #expect(state.confidence[9] < 0.3)
    let fixes = try RubikCore.suggestFixes(state.facelets, confidence: state.confidence)
    #expect(fixes.fixes.first?.facelets == solved)
}

@Test func theSameFaceTwiceIsReported() throws {
    var captured = faces(solved)
    captured[2] = captured[0]
    #expect(try RubikCore.buildState(captured).duplicateCentreFaces == [0, 2])
}

@Test func badCapturesThrow() throws {
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.buildState(Array(faces(solved).prefix(5))) }
    var captured = faces(solved)
    captured[1] = FaceCapture(frames: [])
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.buildState(captured) }
    captured = faces(solved)
    captured[1] = FaceCapture(frames: captured[1].frames, quarterTurns: 4)
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.buildState(captured) }
    captured = faces(solved)
    captured[3] = FaceCapture(frames: [FrameAnalysis(rubik_frame_analysis())])
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.buildState(captured) }
}

@Test func thePreviewReadsAgainstKnownCentres() throws {
    let letters = Array("UUURUUUUL")
    let cells = letters.map { CellSample(lab: palette[$0]!) }
    let analysis = FrameAnalysis(quality: [], cells: cells)
    // Only its own centre known: red and orange are far from white.
    let alone = try RubikCore.previewFace([analysis], face: 0)
    #expect(String(alone.letters) == "UUU?UUUU?")
    #expect(alone.confidence[3] == 0 && alone.centreLab == palette["U"]!)
    // With R and L captured both read.
    let known = try RubikCore.previewFace([analysis], face: 0, anchors: [1: palette["R"]!, 4: palette["L"]!])
    #expect(String(known.letters) == "UUURUUUUL")
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.previewFace([analysis], face: 6) }
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.previewFace([], face: 0) }
}

@Test func theCentreCheckNamesAWrongFace() throws {
    // Green shown where U (white) belongs; orange for L once red is known; red-for-orange.
    #expect(try RubikCore.checkCentre(palette["U"]!, face: 0) == CentreCheck(verdict: .ok, looksLike: nil))
    #expect(try RubikCore.checkCentre(palette["F"]!, face: 0) == CentreCheck(verdict: .wrong, looksLike: 2))
    #expect(try RubikCore.checkCentre(palette["L"]!, face: 4, anchors: [1: palette["R"]!]).verdict == .ok)
    #expect(try RubikCore.checkCentre(palette["R"]!, face: 4, anchors: [1: palette["L"]!])
            == CentreCheck(verdict: .wrong, looksLike: 1))
    #expect(try RubikCore.checkCentre([50, 14, 14], face: 2).verdict == .unsure)
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.checkCentre(palette["U"]!, face: 6) }
}

@Test func steadyFramesAreStableAndAMovedOneIsNot() throws {
    let cells = Array("UUUUUUUUU").map { CellSample(lab: palette[$0]!) }
    let square = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.8, y: 0.8), CGPoint(x: 0.2, y: 0.8)]
    let a = FrameAnalysis(quality: [], corners: square, cells: cells)
    let nudged = FrameAnalysis(quality: [], corners: square.map { CGPoint(x: $0.x + 0.02, y: $0.y) }, cells: cells)
    let moved = FrameAnalysis(quality: [], corners: square.map { CGPoint(x: $0.x + 0.06, y: $0.y) }, cells: cells)
    #expect(try RubikCore.framesStable(a, nudged))
    #expect(try !RubikCore.framesStable(a, moved))
    #expect(try !RubikCore.framesStable(a, FrameAnalysis(quality: .noGrid)))
}

@Test func thePreviewNamesACapturedFaceShownAgain() throws {
    let white = FrameAnalysis(quality: [], cells: Array("UUUUUUUUU").map { CellSample(lab: palette[$0]!) })
    #expect(try RubikCore.previewFace([white], face: 2, anchors: [0: palette["U"]!]).sameCentreAs == [0])
    #expect(try RubikCore.previewFace([white], face: 2, anchors: [1: palette["R"]!]).sameCentreAs.isEmpty)
}
