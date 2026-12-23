#if DEBUG
import CoreVideo
import Foundation
import RubikCore
import Testing

@testable import RubikSolver

// S3-05: the pure parts of the scan recorder, against docs/scan-recordings.md (format 1).

private let guide = CameraPipeline.scanGuide

@Test func theCropOfThePortraitGuideMatchesTheDocument() {
    let crop = RecordingFormat.crop(width: 1920, height: 1080, rotation: 90, guide: guide)
    #expect(crop == PixelCrop(x: 528, y: 108, width: 864, height: 864))
}

/// Upright pixel (u, v) -> stored pixel, the mapping of core/src/frame_analysis.cpp.
private func stored(u: Int, v: Int, width: Int, height: Int, rotation: Int, mirrored: Bool) -> (Int, Int) {
    let uprightWidth = rotation == 90 || rotation == 270 ? height : width
    let u = mirrored ? uprightWidth - 1 - u : u
    switch rotation {
    case 90: return (v, height - 1 - u)
    case 180: return (width - 1 - u, height - 1 - v)
    case 270: return (width - 1 - v, u)
    default: return (u, v)
    }
}

@Test(arguments: [0, 90, 180, 270], [false, true])
func theCropHoldsTheUprightGuideForEveryRotation(rotation: Int, mirrored: Bool) {
    let (width, height) = (1920, 1080)
    let region = CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.3)  // not centred: catches a wrong turn
    let crop = RecordingFormat.crop(width: width, height: height, rotation: rotation, mirrored: mirrored, guide: region)
    #expect(crop.array.allSatisfy { $0 % 2 == 0 })
    #expect(crop.x >= 0 && crop.y >= 0 && crop.x + crop.width <= width && crop.y + crop.height <= height)
    let sideways = rotation == 90 || rotation == 270
    let (uw, uh) = sideways ? (height, width) : (width, height)
    let left = Int(region.minX * Double(uw)), top = Int(region.minY * Double(uh))
    let right = Int(region.maxX * Double(uw)) - 1, bottom = Int(region.maxY * Double(uh)) - 1
    for (u, v) in [(left, top), (right, top), (right, bottom), (left, bottom)] {
        let (x, y) = stored(u: u, v: v, width: width, height: height, rotation: rotation, mirrored: mirrored)
        #expect(crop.x <= x && x < crop.x + crop.width && crop.y <= y && y < crop.y + crop.height,
                "upright (\(u), \(v)) -> stored (\(x), \(y)) outside \(crop.array)")
    }
    // Tight: at most one pixel of rounding to even on each side.
    #expect(abs(crop.width - Int((sideways ? region.height * Double(uh) : region.width * Double(uw)).rounded())) <= 2)
    #expect(abs(crop.height - Int((sideways ? region.width * Double(uw) : region.height * Double(uh)).rounded())) <= 2)
}

@Test func theCropStaysEvenAndInsideForOddValues() {
    let crop = RecordingFormat.crop(width: 101, height: 77, rotation: 270, guide: CGRect(x: 0.03, y: 0.01, width: 0.99, height: 0.999))
    #expect(crop.array.allSatisfy { $0 % 2 == 0 })
    #expect(crop.x + crop.width <= 100 && crop.y + crop.height <= 76)
}

/// A 4:2:0 full-range buffer whose rows are padded to 64 bytes; luma = 3x + 7y, Cb = 100 + x + 10y,
/// Cr = 200 - x - y (chroma coordinates).
private func paddedNV12(width: Int, height: Int) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let attributes = [kCVPixelBufferBytesPerRowAlignmentKey as String: 64] as CFDictionary
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, attributes, &made)
    let buffer = try #require(made)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let luma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)).assumingMemoryBound(to: UInt8.self)
    let chroma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 1)).assumingMemoryBound(to: UInt8.self)
    let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    let chromaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
    for y in 0..<height { for x in 0..<width { luma[y * lumaStride + x] = UInt8((3 * x + 7 * y) & 0xFF) } }
    for y in 0..<(height / 2) {
        for x in 0..<(width / 2) {
            chroma[y * chromaStride + 2 * x] = UInt8(100 + x + 10 * y)
            chroma[y * chromaStride + 2 * x + 1] = UInt8(200 - x - y)
        }
    }
    return buffer
}

@Test func packingCopiesTheCropAsTightNV12() throws {
    let buffer = try paddedNV12(width: 20, height: 12)
    #expect(CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) > 20)  // the test needs padded rows
    let crop = PixelCrop(x: 4, y: 2, width: 10, height: 6)
    let data = try #require(RecordingFormat.packNV12(buffer, crop: crop))
    #expect(data.count == 10 * 6 + 10 * 3)
    let bytes = [UInt8](data)
    for y in 0..<6 {
        for x in 0..<10 { #expect(bytes[y * 10 + x] == UInt8(3 * (x + 4) + 7 * (y + 2))) }
    }
    for y in 0..<3 {
        for x in 0..<5 {
            let (cx, cy) = (x + 2, y + 1)
            #expect(bytes[60 + y * 10 + 2 * x] == UInt8(100 + cx + 10 * cy))
            #expect(bytes[60 + y * 10 + 2 * x + 1] == UInt8(200 - cx - cy))
        }
    }
    #expect(RecordingFormat.colourDescription(of: buffer).range == "full")
    #expect(RecordingFormat.packNV12(buffer, crop: PixelCrop(x: 3, y: 2, width: 10, height: 6)) == nil)
    #expect(RecordingFormat.packNV12(buffer, crop: PixelCrop(x: 12, y: 2, width: 10, height: 6)) == nil)
}

@Test func theColourDescriptionFollowsFormatAndMatrix() throws {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, 8, 8, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &made)
    let buffer = try #require(made)
    CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, .shouldPropagate)
    #expect(RecordingFormat.colourDescription(of: buffer) == ("video", "601"))
    CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    #expect(RecordingFormat.colourDescription(of: buffer) == ("video", "709"))
}

@Test func deflateIsRawAndRoundTrips() throws {
    let original = Data((0..<10_000).map { UInt8(($0 * 7) % 251) })
    let packed = try RecordingFormat.deflate(original)
    #expect(packed.count < original.count)
    // Raw DEFLATE has no zlib header (0x78 …).
    #expect(packed.first != 0x78)
    let unpacked = try (packed as NSData).decompressed(using: .zlib) as Data
    #expect(unpacked == original)
}

/// A deterministic generator (SplitMix64), so the scramble tests are repeatable.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Test func scramblesFollowTheRules() throws {
    var generator = SeededGenerator(state: 2026)
    let axis: [Character: Int] = ["U": 0, "D": 0, "R": 1, "L": 1, "F": 2, "B": 2]
    for _ in 0..<200 {
        let scramble = RecordingFormat.scramble(using: &generator)
        let tokens = scramble.split(separator: " ")
        #expect(tokens.count == 25)
        #expect(tokens.allSatisfy { $0.wholeMatch(of: /[URFDLB](2|')?/) != nil })
        let faces = tokens.map { $0.first! }
        for i in 1..<faces.count { #expect(faces[i] != faces[i - 1], "\(scramble)") }
        for i in 2..<faces.count {
            #expect(!(axis[faces[i]] == axis[faces[i - 1]] && axis[faces[i]] == axis[faces[i - 2]]), "\(scramble)")
        }
        guard case .moves(let moves) = try RubikCore.parseMoves(scramble) else {
            Issue.record("core rejected \(scramble)")
            continue
        }
        #expect(moves.map(\.description).joined(separator: " ") == scramble)
    }
}

@Test func theGroundTruthComesFromTheCore() throws {
    // TDD §6 golden fixture: U on solved.
    #expect(try RecordingFormat.facelets(after: "U") == "UUUUUUUUUBBBRRRRRRRRRFFFFFFDDDDDDDDDFFFLLLLLLLLLBBBBBB")
    let state = try RecordingFormat.facelets(after: "R U2 F' L D B2")
    #expect(state.count == 54)
    #expect(RecordingFormat.stickers(of: "F", in: state) == Array(state.dropFirst(18).prefix(9)))
    #expect(RecordingFormat.stickers(of: "U", in: RecordingFormat.solvedFacelets) == Array("UUUUUUUUU"))
    #expect(RecordingFormat.stickers(of: "B", in: RecordingFormat.solvedFacelets) == Array("BBBBBBBBB"))
}

@Test func idsAndTimestampsAreUTC() throws {
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-12T15:30:12Z"))
    #expect(RecordingFormat.sessionID(date: date, suffix: 0xA3F9) == "20261212-153012-a3f9")
    #expect(RecordingFormat.sessionID(date: date, suffix: 5) == "20261212-153012-0005")
    #expect(RecordingFormat.timestamp(date) == "2026-12-12T15:30:12Z")
    #expect(RecordingFormat.fileName(face: "F", condition: "normal", index: 0) == "F-normal-0.nv12.deflate")
}

@Test func sessionJSONUsesTheDocumentsKeys() throws {
    let frame = RecordedFrame(
        file: "F-normal-0.nv12.deflate", time: 12.533, width: 864, height: 864,
        source: .init(width: 1920, height: 1080, crop: [528, 108, 864, 864]), rotation: 90, mirrored: false,
        range: "full", matrix: "709", live: .init(quality: 0, gridFound: true))
    let burst = RecordedBurst(
        face: "F", condition: "normal", verified: true,
        capture: .init(iso: 64, exposureMs: 16.6, whiteBalance: [2.01, 1, 1.72], lensPosition: 0.82, torch: false,
                       locked: false),
        frames: [frame])
    let session = RecordedSession(
        id: "20261212-153012-a3f9", set: "heldout", created: "2026-12-12T15:30:12Z",
        device: .init(model: "iPhone15,2", system: "27.2.1", app: "0.0.0 (176)"),
        cube: .init(label: "A", kind: "stickered"), lighting: "daylight", note: "", scramble: "R U2 F'",
        facelets: RecordingFormat.solvedFacelets, bursts: [burst])
    let data = try RecordingFormat.encode(session)
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(Set(json.keys) == ["format", "id", "set", "created", "device", "cube", "lighting", "note", "scramble",
                               "facelets", "bursts"])
    #expect(json["format"] as? Int == 1)
    #expect(Set(((json["device"] as? [String: Any]) ?? [:]).keys) == ["model", "system", "app"])
    #expect(Set(((json["cube"] as? [String: Any]) ?? [:]).keys) == ["label", "kind"])
    let burstJSON = try #require((json["bursts"] as? [[String: Any]])?.first)
    #expect(Set(burstJSON.keys) == ["face", "condition", "verified", "capture", "frames"])
    let capture = try #require(burstJSON["capture"] as? [String: Any])
    #expect(Set(capture.keys) == ["iso", "exposure_ms", "white_balance", "lens_position", "torch", "locked"])
    #expect(capture["white_balance"] as? [Double] == [2.01, 1, 1.72])
    let frameJSON = try #require((burstJSON["frames"] as? [[String: Any]])?.first)
    #expect(Set(frameJSON.keys) == ["file", "time", "width", "height", "source", "rotation", "mirrored", "range",
                                    "matrix", "roi", "live"])
    #expect(frameJSON["roi"] as? [Double] == [0, 0, 1, 1])
    #expect(frameJSON["mirrored"] as? Bool == false)
    #expect(frameJSON["time"] as? Double == 12.533)
    let source = try #require(frameJSON["source"] as? [String: Any])
    #expect(Set(source.keys) == ["width", "height", "crop"])
    #expect(source["crop"] as? [Int] == [528, 108, 864, 864])
    let live = try #require(frameJSON["live"] as? [String: Any])
    #expect(Set(live.keys) == ["quality", "grid_found"])
    #expect(live["grid_found"] as? Bool == true)
    #expect(try JSONDecoder().decode(RecordedSession.self, from: data) == session)
}
/// Held-out sessions may keep a trial or held-out cube state; development ones only a
/// development state, so calibration never sees a held-out sticker layout.
@Test func cubeStatesAreReusedOnlyWithinTheAllowedSets() {
    #expect(RecordingFormat.mayReuseState(of: "trial", in: "heldout"))
    #expect(RecordingFormat.mayReuseState(of: "heldout", in: "heldout"))
    #expect(!RecordingFormat.mayReuseState(of: "development", in: "heldout"))
    #expect(RecordingFormat.mayReuseState(of: "development", in: "development"))
    #expect(!RecordingFormat.mayReuseState(of: "heldout", in: "development"))
    #expect(!RecordingFormat.mayReuseState(of: "trial", in: "development"))
    #expect(RecordingFormat.mayReuseState(of: "heldout", in: "trial"))
}

/// The kind comes from the cube's most recent session, so an early mislabel does not stick.
@Test func aCubesKindComesFromItsLatestSession() {
    func session(_ label: String, _ kind: String, _ created: String) -> RecordedSession {
        RecordedSession(id: "x", set: "development", created: created,
                        device: .init(model: "", system: "", app: ""), cube: .init(label: label, kind: kind),
                        lighting: "daylight", note: "", scramble: "", facelets: "", bursts: [])
    }
    let sessions = [session("B", "stickered", "2026-12-12T13:12:25Z"),
                    session("B", "stickerless", "2026-12-23T18:16:22Z"),
                    session("A", "stickered", "2026-12-23T18:41:03Z")]
    #expect(RecordingFormat.knownKind(of: "B", in: sessions) == "stickerless")
    #expect(RecordingFormat.knownKind(of: " A ", in: sessions) == "stickered")
    #expect(RecordingFormat.knownKind(of: "C", in: sessions) == nil)
}

/// Rule 5: a state entered by hand must be complete, legal, solvable and scrambled, and for
/// development not a state of another set.
@Test func anEnteredStateIsCheckedByTheCore() throws {
    let scrambled = try RecordingFormat.facelets(after: "R U F'")
    #expect(RecordingFormat.enteredStateProblem(scrambled, set: "development", heldoutStates: []) == nil)
    #expect(RecordingFormat.enteredStateProblem(FaceEditing.blank, set: "development", heldoutStates: [])?
        .contains("no colour") == true)
    #expect(RecordingFormat.enteredStateProblem(FaceLetter.solvedFacelets, set: "trial", heldoutStates: [])?
        .contains("solved") == true)
    var chars = Array(scrambled)
    chars.swapAt(0, 1)  // corner and edge stickers of different colours
    if chars[0] != chars[1] {
        #expect(RecordingFormat.enteredStateProblem(String(chars), set: "trial", heldoutStates: []) != nil)
    }
    chars = Array(scrambled)
    chars[0] = chars[0] == "U" ? "R" : "U"  // one recoloured sticker: ten of one colour
    #expect(RecordingFormat.enteredStateProblem(String(chars), set: "trial", heldoutStates: [])?
        .contains("9 times") == true)
    #expect(RecordingFormat.enteredStateProblem(scrambled, set: "development", heldoutStates: [scrambled])?
        .contains("held-out") == true)
    #expect(RecordingFormat.enteredStateProblem(scrambled, set: "heldout", heldoutStates: [scrambled]) == nil)
}

@MainActor @Test func aSessionWithAnEnteredStateHasNoScramble() throws {
    let state = try RecordingFormat.facelets(after: "L D2 B")
    let recorder = try ScanRecorder(setup: .init(), entered: state)
    defer { recorder.discard() }
    #expect(recorder.isEntered)
    #expect(recorder.scramble.isEmpty)
    #expect(recorder.facelets == state)
    #expect(recorder.session.scramble.isEmpty)
    // Keeping that state later keeps the entered facelets.
    let again = try ScanRecorder(setup: .init(), reusing: recorder.session)
    defer { again.discard() }
    #expect(again.isEntered && again.facelets == state)
    #expect(throws: RubikCoreError.self) { try ScanRecorder(setup: .init(), entered: FaceLetter.solvedFacelets) }
    #expect(throws: RubikCoreError.self) { try ScanRecorder(setup: .init(), entered: FaceEditing.blank) }
}
#endif
