import CoreGraphics
import Foundation
import RubikCore
import Testing

@testable import RubikSolver

// S3-07: the scan screen's model. Prompts for every quality flag, the capture order, the net
// filling with tentative letters, and the state built from six faces.

private let palette: [Character: SIMD3<Float>] = [
    "U": [92, 0, 2], "R": [45, 62, 40], "F": [58, -52, 30],
    "D": [86, -6, 78], "L": [64, 42, 66], "B": [38, 12, -55],
]
private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

private let square = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.8, y: 0.8), CGPoint(x: 0.2, y: 0.8)]

@MainActor private func frame(_ face: FaceLetter, in facelets: String = solved, quality: FrameQuality = []) -> FrameAnalysis {
    let letters = Array(facelets)
    return FrameAnalysis(quality: quality, corners: square,
                         cells: (0..<9).map { CellSample(lab: palette[letters[face.index * 9 + $0]] ?? [50, 0, 0]) })
}

@MainActor private func feed(_ scan: ScanModel, _ analysis: FrameAnalysis, times: Int = 3) {
    for _ in 0..<times { scan.receive(analysis) }
}

@Test func everyQualityFlagHasItsOwnPrompt() {
    let flags: [FrameQuality] = [.lowLight, .glare, .blur, .noGrid, .clipped, .tooSmall, .skewed]
    let prompts = flags.map { ScanPrompt($0) }
    #expect(Set(prompts.map(\.id)).count == flags.count)
    #expect(!prompts.contains(.ready) && !prompts.contains(.hold) && !prompts.contains(.unsteady))
    #expect(ScanPrompt([]) == .ready)
    #expect(Set(ScanPrompt.allCases.map { String(localized: $0.text) }).count == ScanPrompt.allCases.count)
    #expect(ScanPrompt.priority.count == flags.count)
}

@Test func theMostUrgentFlagWins() {
    #expect(ScanPrompt([.noGrid, .lowLight]) == .lowLight)
    #expect(ScanPrompt([.noGrid, .blur]) == .blur)
    #expect(ScanPrompt([.skewed, .glare]) == .glare)
    #expect(ScanPrompt([.skewed, .tooSmall]) == .tooSmall)
}

@MainActor @Test func aPromptChangesOnlyAfterItPersists() {
    let scan = ScanModel()
    scan.autoCapture = false
    scan.receive(frame(.f))
    #expect(scan.prompt == .unsteady, "one frame is not yet steady")
    feed(scan, frame(.f))
    #expect(scan.prompt == .ready)
    scan.receive(frame(.f, quality: .glare))
    scan.receive(frame(.f, quality: .glare))
    #expect(scan.prompt == .ready)
    scan.receive(frame(.f, quality: .glare))
    #expect(scan.prompt == .glare)
}

// D-021: a face with another face's centre colour waits, with a prompt naming both colours;
// the shutter keeps it and turns the check off for the rest of the scan.
@MainActor @Test func aWrongCentreWaitsUntilTheShutterKeepsIt() {
    let scan = ScanModel()
    let swappedFB = "UUUUUUUUURRRRRRRRRBBBBBBBBBDDDDDDDDDLLLLLLLLLFFFFFFFFF"  // blue where green goes
    feed(scan, frame(.f, in: swappedFB), times: 6)
    #expect(scan.showsWrongCentre && !scan.shouldAutoCapture && scan.canCapture)
    #expect(scan.prompt == .wrongCentre(seen: .b, expected: .f))
    #expect(scan.capture())
    #expect(!scan.checksCentres)
    feed(scan, frame(.r, in: swappedFB), times: 6)
    #expect(scan.shouldAutoCapture)
    #expect(scan.snapshot.checksCentres == false)
    scan.reset()
    #expect(scan.checksCentres)
}

// Orange captured as R (cube turned the wrong way), then red shown for L.
@MainActor @Test func redForOrangeAfterOrangeWasTakenAsRedIsSwapped() {
    let scan = ScanModel()
    let turnedWrong = "UUUUUUUUULLLLLLLLLFFFFFFFFFDDDDDDDDDRRRRRRRRRBBBBBBBBB"
    for face in [FaceLetter.f, .r, .b] {
        feed(scan, frame(face, in: turnedWrong), times: 6)
        #expect(scan.shouldAutoCapture, "\(face)")
        scan.capture()
    }
    feed(scan, frame(.l, in: turnedWrong), times: 6)
    #expect(scan.prompt == .swapped && !scan.shouldAutoCapture)
}

@MainActor @Test func autoCaptureWaitsForFiveSteadyFramesOfANewFace() {
    let scan = ScanModel()
    for _ in 0..<4 { scan.receive(frame(.f)) }
    #expect(!scan.shouldAutoCapture && scan.canCapture)
    scan.receive(frame(.f))
    #expect(scan.shouldAutoCapture && scan.prompt == .hold)
    scan.capture()
    // Still looking at F: never captured again as R.
    feed(scan, frame(.f), times: 8)
    #expect(scan.showsCapturedFace && !scan.shouldAutoCapture)
    #expect(scan.prompt == .sameFace)
    // A frame that jumped restarts the count.
    for _ in 0..<4 { scan.receive(frame(.r)) }
    let moved = FrameAnalysis(quality: [], corners: square.map { CGPoint(x: $0.x + 0.1, y: $0.y) },
                              cells: frame(.r).cells)
    scan.receive(moved)
    #expect(!scan.shouldAutoCapture)
    for _ in 0..<4 { scan.receive(moved) }
    #expect(scan.shouldAutoCapture)
    scan.autoCapture = false
    #expect(!scan.shouldAutoCapture && scan.canCapture)
}

@MainActor @Test func facesAreCapturedInScanOrderAndFillTheNet() throws {
    let scan = ScanModel()
    #expect(scan.currentFace == .f && !scan.canCapture)
    #expect(!scan.capture())
    for (step, face) in ScanModel.order.enumerated() {
        #expect(scan.currentFace == face && scan.step == step)
        feed(scan, frame(face, quality: .blur))
        #expect(!scan.canCapture)
        feed(scan, frame(face))
        #expect(scan.livePreview?.letters[4] == face.rawValue)
        #expect(scan.capture())
        #expect(scan.netFacelets.stickers(of: face) == Array(repeating: face.rawValue, count: 9))
    }
    #expect(scan.isComplete && scan.netFacelets == solved)
    let state = try scan.buildState()
    #expect(state.facelets == solved && state.unresolved.isEmpty)
}

@MainActor @Test func aScrambledScanBuildsTheScrambledCube() throws {
    let cube = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"
    let scan = ScanModel()
    for face in ScanModel.order {
        feed(scan, frame(face, in: cube))
        scan.capture()
    }
    #expect(try scan.buildState().facelets == cube)
}

@MainActor @Test func redoingTheLastFaceAndStartingOver() {
    let scan = ScanModel()
    feed(scan, frame(.f))
    scan.capture()
    feed(scan, frame(.r))
    scan.capture()
    scan.undoLast()
    #expect(scan.currentFace == .r && scan.netFacelets.stickers(of: .r).allSatisfy { $0 == "?" })
    #expect(!scan.canCapture, "the frames before the redo are not reused")
    scan.reset()
    #expect(scan.step == 0 && scan.prompt == nil && scan.netFacelets.allSatisfy { $0 == "?" })
}

@MainActor @Test func theSameFaceTwiceIsCaught() throws {
    let scan = ScanModel()
    for face in ScanModel.order {
        feed(scan, frame(face == .b ? .f : face))
        scan.capture()
    }
    #expect(try scan.buildState().duplicateCentreFaces == [2, 5])
}

// S3-09: one face captured again from review, the scan's markers, and the saved snapshot.

@MainActor private func scanned(_ facelets: String = solved) -> ScanModel {
    let scan = ScanModel()
    scan.autoCapture = false
    for face in ScanModel.order {
        feed(scan, frame(face, in: facelets))
        scan.capture()
    }
    return scan
}

@MainActor @Test func aRetakeCapturesOnlyThatFace() throws {
    let scan = scanned()
    scan.finish(try scan.buildState(), facelets: solved)
    scan.retake(.b)
    #expect(scan.currentFace == .b && scan.retaking == .b && scan.lastCaptured == nil)
    #expect(scan.netFacelets.stickers(of: .b).allSatisfy { $0 == "?" })
    #expect(scan.netFacelets.stickers(of: .u).allSatisfy { $0 == "U" })
    // The other faces' centres are known, so B's own centre is new: no "same face" block.
    feed(scan, frame(.b))
    #expect(!scan.showsCapturedFace && scan.capture())
    #expect(scan.isComplete)
    #expect(try scan.buildState().facelets == solved)
}

@MainActor @Test func finishingARetakeKeepsTheOtherFacesMarkers() throws {
    let cube = "?" + solved.dropFirst()  // U1 grey: unresolved
    let scan = scanned(cube)
    let first = try scan.buildState()
    #expect(first.unresolved == [0])
    scan.finish(first, facelets: first.facelets)
    scan.retake(.r)
    feed(scan, frame(.r))
    scan.capture()
    scan.finish(try scan.buildState(), facelets: first.facelets)
    #expect(scan.result?.unresolved == [0], "U's marker survives a retake of R")
    #expect(scan.retaking == nil)
}

@MainActor @Test func onlyStickersStillAsScannedAreMarked() {
    let result = ScanModel.Result(facelets: solved, confidence: Array(repeating: 1, count: 54), unresolved: [0, 9])
    #expect(ReviewView.uncertain(result, facelets: solved) == [0, 9])
    let edited = "R" + solved.dropFirst()
    #expect(ReviewView.uncertain(result, facelets: edited) == [9])
    #expect(ReviewView.uncertain(nil, facelets: solved).isEmpty)
}

@MainActor @Test func theSnapshotRestoresTheScan() throws {
    let scan = ScanModel()
    scan.autoCapture = false
    for face in ScanModel.order.prefix(3) {
        feed(scan, frame(face))
        scan.capture()
    }
    let data = try JSONEncoder().encode(scan.snapshot)
    let restored = ScanModel()
    restored.restore(try JSONDecoder().decode(ScanModel.Snapshot.self, from: data))
    #expect(restored.step == 3 && restored.currentFace == .l)
    #expect(restored.netFacelets == scan.netFacelets)
    #expect(restored.snapshot == scan.snapshot)
}
