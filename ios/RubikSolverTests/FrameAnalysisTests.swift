import CoreGraphics
import CoreVideo
import Foundation
import RubikCore
import Testing
import simd

// S3-02 on the device: a cube face drawn with Core Graphics into camera-shaped pixel buffers
// (landscape sensor buffers turned 90° for a portrait screen, BGRA and NV12) must give the
// grid and the right sticker colours through RubikCore.analyzeFrame. The core's fixtures
// (spec/fixtures/frames.txt) cover the detection cases; this covers real CVPixelBuffer
// layouts, independently drawn.

private let face: [(Double, Double, Double)] = [  // sRGB, row-major as the face shows
    (0.92, 0.92, 0.90), (0.75, 0.10, 0.12), (0.10, 0.62, 0.25),
    (0.95, 0.82, 0.10), (0.05, 0.28, 0.72), (0.96, 0.42, 0.08),
    (0.92, 0.92, 0.90), (0.75, 0.10, 0.12), (0.10, 0.62, 0.25),
]

/// A landscape BGRA buffer holding the upright portrait scene turned a quarter counter-
/// clockwise, as the back camera delivers it (rotation 90 turns it upright).
private func cameraBuffer(width: Int = 1920, height: Int = 1080, angle: Double = 8) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &made)
    let buffer = try #require(made)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let context = try #require(CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
    // Draw in upright portrait coordinates (origin top-left, y down, width = buffer height):
    // flip Core Graphics' y axis, then map upright (u, v) to stored (v, height - 1 - u).
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.concatenate(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: CGFloat(height)))
    let uprightWidth = CGFloat(height), uprightHeight = CGFloat(width)
    context.setFillColor(CGColor(srgbRed: 0.45, green: 0.44, blue: 0.42, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: uprightWidth, height: uprightHeight))
    let side = uprightWidth * 0.62, cell = side / 3
    context.translateBy(x: uprightWidth / 2, y: uprightHeight / 2)
    context.rotate(by: CGFloat(angle * .pi / 180))
    context.setFillColor(CGColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1))
    context.fill(CGRect(x: -side / 2 - 6, y: -side / 2 - 6, width: side + 12, height: side + 12))
    for (index, colour) in face.enumerated() {
        let row = CGFloat(index / 3), col = CGFloat(index % 3)
        context.setFillColor(CGColor(srgbRed: colour.0, green: colour.1, blue: colour.2, alpha: 1))
        context.fill(CGRect(x: -side / 2 + col * cell + 7, y: -side / 2 + row * cell + 7,
                            width: cell - 14, height: cell - 14))
    }
    return buffer
}

/// The same picture as NV12 (video range, BT.709), encoded here from the BGRA bytes.
private func nv12(from bgra: CVPixelBuffer) throws -> CVPixelBuffer {
    let width = CVPixelBufferGetWidth(bgra), height = CVPixelBufferGetHeight(bgra)
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &made)
    let out = try #require(made)
    CVBufferSetAttachment(out, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    CVPixelBufferLockBaseAddress(bgra, .readOnly)
    CVPixelBufferLockBaseAddress(out, [])
    defer {
        CVPixelBufferUnlockBaseAddress(out, [])
        CVPixelBufferUnlockBaseAddress(bgra, .readOnly)
    }
    let src = CVPixelBufferGetBaseAddress(bgra)!.assumingMemoryBound(to: UInt8.self)
    let srcRow = CVPixelBufferGetBytesPerRow(bgra)
    let luma = CVPixelBufferGetBaseAddressOfPlane(out, 0)!.assumingMemoryBound(to: UInt8.self)
    let lumaRow = CVPixelBufferGetBytesPerRowOfPlane(out, 0)
    let chroma = CVPixelBufferGetBaseAddressOfPlane(out, 1)!.assumingMemoryBound(to: UInt8.self)
    let chromaRow = CVPixelBufferGetBytesPerRowOfPlane(out, 1)
    let kr = 0.2126, kb = 0.0722, kg = 1 - kr - kb
    func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let p = src + y * srcRow + x * 4
        return (Double(p[2]) / 255, Double(p[1]) / 255, Double(p[0]) / 255)
    }
    for y in 0..<height {
        for x in 0..<width {
            let (r, g, b) = rgb(x, y)
            luma[y * lumaRow + x] = UInt8(clamping: Int((16 + 219 * (kr * r + kg * g + kb * b)).rounded()))
        }
    }
    for y in 0..<(height / 2) {
        for x in 0..<(width / 2) {
            let (r, g, b) = rgb(x * 2, y * 2)
            let l = kr * r + kg * g + kb * b
            chroma[y * chromaRow + x * 2] = UInt8(clamping: Int((128 + 224 * (b - l) / (2 * (1 - kb))).rounded()))
            chroma[y * chromaRow + x * 2 + 1] = UInt8(clamping: Int((128 + 224 * (r - l) / (2 * (1 - kr))).rounded()))
        }
    }
    return out
}

private func expectTheFace(_ analysis: FrameAnalysis) {
    #expect(analysis.isUsable, "quality \(analysis.quality.rawValue)")
    #expect(analysis.cells.count == 9)
    for (index, cell) in analysis.cells.enumerated() {
        let nearest = face.indices.min { a, b in
            func d(_ k: Int) -> Float {
                let c = face[k]
                return simd_distance_squared(cell.rgb, SIMD3(Float(c.0), Float(c.1), Float(c.2)))
            }
            return d(a) < d(b)
        }!
        #expect(face[nearest] == face[index], "cell \(index) reads like cell \(nearest)")
    }
    // The face is centred: the corners surround the middle of the image.
    let centre = analysis.corners.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / 4, y: $0.y + $1.y / 4) }
    #expect(abs(centre.x - 0.5) < 0.02 && abs(centre.y - 0.5) < 0.02)
}

private let guide = CGRect(x: 0.1, y: 0.25, width: 0.8, height: 0.5)

@Test func analysesABackCameraBGRAFrame() throws {
    expectTheFace(try RubikCore.analyzeFrame(cameraBuffer(), rotation: 90, guide: guide))
}

@Test func analysesABackCameraNV12Frame() throws {
    expectTheFace(try RubikCore.analyzeFrame(nv12(from: cameraBuffer(angle: -12)), rotation: 90, guide: guide))
}
