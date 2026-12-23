#if DEBUG
import CoreGraphics
import CoreVideo
import Foundation
import RubikCore

// Scan recordings, format version 1 (S3-05, docs/scan-recordings.md): the pure parts of the
// Debug scan recorder. The document is the contract with scripts/scan_recordings.py; keep
// key names, file names and units exactly as it states them.

/// A rectangle in sensor pixels: `x, y, width, height`, all even.
struct PixelCrop: Equatable, Sendable {
    var x: Int, y: Int, width: Int, height: Int

    var array: [Int] { [x, y, width, height] }
}

enum RecordingFormat {
    static let version = 1
    static let solvedFacelets = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
    /// Scan order (TDD §7.1).
    static let faceOrder: [Character] = ["F", "R", "B", "L", "U", "D"]
    static let burstLength = 6
    static let conditions = ["dim", "glare", "motion", "far", "angled", "clipped"]

    /// Where the upright guide region (fractions of the upright frame) lies in a stored
    /// `width`×`height` buffer that `rotation` clockwise degrees turn upright (and that is
    /// mirrored before that, if `mirrored`), as `rubik_frame` defines them. Edges are widened
    /// to even pixels and clamped inside the buffer.
    static func crop(width: Int, height: Int, rotation: Int, mirrored: Bool = false, guide: CGRect) -> PixelCrop {
        let sideways = rotation == 90 || rotation == 270
        let uprightWidth = Double(sideways ? height : width), uprightHeight = Double(sideways ? width : height)
        var ux = guide.minX * uprightWidth
        let uy = guide.minY * uprightHeight
        let uw = guide.width * uprightWidth, uh = guide.height * uprightHeight
        if mirrored { ux = uprightWidth - ux - uw }
        let w = Double(width), h = Double(height)
        let (x, y, cw, ch): (Double, Double, Double, Double)
        switch rotation {
        case 90: (x, y, cw, ch) = (uy, h - (ux + uw), uh, uw)
        case 180: (x, y, cw, ch) = (w - (ux + uw), h - (uy + uh), uw, uh)
        case 270: (x, y, cw, ch) = (w - (uy + uh), ux, uh, uw)
        default: (x, y, cw, ch) = (ux, uy, uw, uh)
        }
        func evenDown(_ v: Double) -> Int { Int((v / 2).rounded(.down)) * 2 }
        func evenUp(_ v: Double) -> Int { Int((v / 2).rounded(.up)) * 2 }
        let maxX = width / 2 * 2, maxY = height / 2 * 2
        let left = min(max(0, evenDown(x + 1e-6)), maxX), top = min(max(0, evenDown(y + 1e-6)), maxY)
        let right = min(max(left, evenUp(x + cw - 1e-6)), maxX), bottom = min(max(top, evenUp(y + ch - 1e-6)), maxY)
        return PixelCrop(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// `crop` of a 4:2:0 bi-planar buffer as tightly packed NV12: the luma rows, then the
    /// interleaved Cb, Cr rows at half resolution, no padding. nil for another pixel format
    /// or a crop outside the buffer (it must be even, as `crop(…)` makes it).
    static func packNV12(_ buffer: CVPixelBuffer, crop: PixelCrop) -> Data? {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              crop.x % 2 == 0, crop.y % 2 == 0, crop.width % 2 == 0, crop.height % 2 == 0,
              crop.x >= 0, crop.y >= 0, crop.width > 0, crop.height > 0,
              crop.x + crop.width <= CVPixelBufferGetWidth(buffer),
              crop.y + crop.height <= CVPixelBufferGetHeight(buffer),
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { return nil }
        let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chromaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        let chromaRows = crop.height / 2
        var data = Data(count: crop.width * crop.height + crop.width * chromaRows)
        data.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            guard let base = out.baseAddress else { return }
            var offset = 0
            for row in crop.y..<(crop.y + crop.height) {
                base.advanced(by: offset).copyMemory(from: luma.advanced(by: row * lumaStride + crop.x),
                                                     byteCount: crop.width)
                offset += crop.width
            }
            // One Cb, Cr pair per two luma columns: the pair for column x starts at byte x.
            for row in (crop.y / 2)..<(crop.y / 2 + chromaRows) {
                base.advanced(by: offset).copyMemory(from: chroma.advanced(by: row * chromaStride + crop.x),
                                                     byteCount: crop.width)
                offset += crop.width
            }
        }
        return data
    }

    /// The buffer's YUV range ("full" or "video") and matrix ("709" if the buffer says so,
    /// else "601"), as `RubikCore.analyzeFrame` reads them.
    static func colourDescription(of buffer: CVPixelBuffer) -> (range: String, matrix: String) {
        let full = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        let matrix = CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) as? String
        return (full ? "full" : "video", matrix == (kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String) ? "709" : "601")
    }

    /// Raw DEFLATE (RFC 1951, no zlib header), as the format asks.
    static func deflate(_ data: Data) throws -> Data {
        try (data as NSData).compressed(using: .zlib) as Data
    }

    /// A random scramble of `length` moves: faces URFDLB turned once, twice or back, never the
    /// same face twice in a row and never three moves in a row on one axis (R L R).
    static func scramble(length: Int = 25, using generator: inout some RandomNumberGenerator) -> String {
        let faces = Array("URFDLB")
        func axis(_ face: Int) -> Int { face % 3 }  // U/D, R/L, F/B
        var chosen: [Int] = []
        var tokens: [String] = []
        while tokens.count < length {
            let face = Int.random(in: 0..<6, using: &generator)
            if let last = chosen.last {
                if face == last { continue }
                if chosen.count >= 2, axis(last) == axis(face), axis(chosen[chosen.count - 2]) == axis(face) { continue }
            }
            chosen.append(face)
            tokens.append(String(faces[face]) + ["", "2", "'"][Int.random(in: 0..<3, using: &generator)])
        }
        return tokens.joined(separator: " ")
    }

    /// The state the scramble leaves a solved cube in, computed by the core.
    static func facelets(after scramble: String) throws -> String {
        guard case .moves(let moves) = try RubikCore.parseMoves(scramble) else { throw RubikCoreError.invalidArgument }
        return try RubikCore.applyMoves(moves, to: solvedFacelets)
    }

    /// The nine letters of `face` in `facelets` (URFDLB, nine per face, row-major).
    static func stickers(of face: Character, in facelets: String) -> [Character] {
        guard let index = Array("URFDLB").firstIndex(of: face) else { return [] }
        return Array(Array(facelets).dropFirst(index * 9).prefix(9))
    }

    /// "YYYYMMDD-HHMMSS-xxxx" (UTC, four random hex digits).
    static func sessionID(date: Date, suffix: UInt16) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date) + "-" + String(format: "%04x", suffix)
    }

    /// ISO 8601 UTC to the second: "2026-12-12T15:30:12Z".
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    static func fileName(face: Character, condition: String, index: Int) -> String {
        "\(face)-\(condition)-\(index).nv12.deflate"
    }

    static func encode(_ session: RecordedSession) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(session)
    }

    /// The saved sessions in Documents/recordings/<set>/<id>/session.json, newest first.
    static func savedSessions() -> [RecordedSession] {
        guard let documents = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                           appropriateFor: nil, create: false) else { return [] }
        let root = documents.appendingPathComponent("recordings", isDirectory: true)
        let fm = FileManager.default
        var sessions: [RecordedSession] = []
        for set in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] {
            let folder = root.appendingPathComponent(set, isDirectory: true)
            for id in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
                let file = folder.appendingPathComponent(id).appendingPathComponent("session.json")
                if let data = try? Data(contentsOf: file),
                   let session = try? JSONDecoder().decode(RecordedSession.self, from: data) {
                    sessions.append(session)
                }
            }
        }
        return sessions.sorted { $0.created > $1.created }
    }

    /// Why a state entered by hand cannot be a session's ground truth, or nil if it can: it
    /// must be complete, legal and solvable (checked by the core), not solved, and for the
    /// development set not the state of a held-out session (rule 6). docs/scan-recordings.md,
    /// rule 5; the scripts check the same with the oracle.
    static func enteredStateProblem(_ facelets: String, set: String, heldoutStates: Set<String>) -> String? {
        let failures: [ValidationFailure]
        do { failures = try RubikCore.validate(facelets) } catch { return "The core could not check it: \(error)" }
        if let first = failures.first {
            switch first.kind {
            case .wrongLength, .unknownSticker:
                return "Some stickers have no colour yet."
            case .colorCount:
                let counts = failures.filter { $0.kind == .colorCount }
                    .map { "\($0.symbol.map(String.init) ?? "?") \($0.count)" }
                return "Each colour must appear 9 times (\(counts.joined(separator: ", ")))."
            case .wrongCenter:
                return "A centre is wrong."
            case .unknownPiece, .duplicatePiece:
                return "Some stickers form a piece that does not exist or appears twice; check the highlighted faces."
            case .edgeFlip, .cornerTwist, .parity:
                return "Not a solvable cube: a twisted corner, a flipped edge or two swapped stickers."
            case .unrecognized(let raw):
                return "Not a legal cube (failure \(raw))."
            }
        }
        if facelets == FaceLetter.solvedFacelets { return "That is the solved cube; scramble it first." }
        if set == "development" && heldoutStates.contains(facelets) {
            return "That is a held-out state; development sessions need a different one (rule 6)."
        }
        return nil
    }

    /// The kind of cube `label` in its most recent saved session (nil if it has none), so the
    /// kind is not picked again for every session. `sessions` may be in any order.
    static func knownKind(of label: String, in sessions: [RecordedSession]) -> String? {
        let label = label.trimmingCharacters(in: .whitespaces)
        return sessions.filter { $0.cube.label == label }.max { $0.created < $1.created }?.cube.kind
    }

    /// Whether a session of `set` may keep the cube state of an earlier session of `earlier`:
    /// development states must never be held-out (or trial) states, so the calibration never
    /// sees the held-out pictures' sticker layout (docs/scan-recordings.md, rule 6).
    static func mayReuseState(of earlier: String, in set: String) -> Bool {
        switch set {
        case "development": return earlier == "development"
        case "heldout": return earlier == "heldout" || earlier == "trial"
        default: return true
        }
    }
}

// MARK: session.json

struct RecordedSession: Codable, Equatable, Sendable {
    struct Device: Codable, Equatable, Sendable {
        var model: String
        var system: String
        var app: String
    }

    struct Cube: Codable, Equatable, Sendable {
        var label: String
        var kind: String
    }

    var format = RecordingFormat.version
    var id: String
    var set: String
    var created: String
    var device: Device
    var cube: Cube
    var lighting: String
    var note: String
    var scramble: String
    var facelets: String
    var bursts: [RecordedBurst]
}

struct RecordedBurst: Codable, Equatable, Sendable {
    struct Capture: Codable, Equatable, Sendable {
        var iso: Double
        var exposureMs: Double
        var whiteBalance: [Double]
        var lensPosition: Double
        var torch: Bool
        var locked: Bool

        enum CodingKeys: String, CodingKey {
            case iso, torch, locked
            case exposureMs = "exposure_ms"
            case whiteBalance = "white_balance"
            case lensPosition = "lens_position"
        }

        init(iso: Double, exposureMs: Double, whiteBalance: [Double], lensPosition: Double, torch: Bool, locked: Bool) {
            self.iso = iso
            self.exposureMs = exposureMs
            self.whiteBalance = whiteBalance
            self.lensPosition = lensPosition
            self.torch = torch
            self.locked = locked
        }

        init(_ settings: CameraPipeline.CaptureSettings) {
            self.init(iso: settings.iso, exposureMs: settings.exposureMilliseconds, whiteBalance: settings.whiteBalance,
                      lensPosition: settings.lensPosition, torch: settings.torch, locked: settings.locked)
        }
    }

    var face: String
    var condition: String
    var verified: Bool
    var capture: Capture
    var frames: [RecordedFrame]
}

struct RecordedFrame: Codable, Equatable, Sendable {
    struct Source: Codable, Equatable, Sendable {
        var width: Int
        var height: Int
        var crop: [Int]
    }

    struct Live: Codable, Equatable, Sendable {
        var quality: Int
        var gridFound: Bool

        enum CodingKeys: String, CodingKey {
            case quality
            case gridFound = "grid_found"
        }
    }

    var file: String
    var time: Double
    var width: Int
    var height: Int
    var source: Source
    var rotation: Int
    var mirrored: Bool
    var range: String
    var matrix: String
    var roi: [Double] = [0, 0, 1, 1]
    var live: Live
}
#endif
