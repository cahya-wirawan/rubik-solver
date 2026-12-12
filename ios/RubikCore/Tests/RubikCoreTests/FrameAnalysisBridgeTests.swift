import CoreGraphics
import CoreVideo
import Testing

@testable import RubikCore

// S3-02: the Swift bridge of rubik_analyze_frame. The core's own fixtures
// (spec/fixtures/frames.txt) cover detection; these cover the CVPixelBuffer mapping.

private func makeBuffer(_ format: OSType, width: Int = 120, height: Int = 160) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(nil, width, height, format, nil, &buffer)
    return try #require(status == kCVReturnSuccess ? buffer : nil)
}

private func fill(_ buffer: CVPixelBuffer, with byte: UInt8) {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    if CVPixelBufferIsPlanar(buffer) {
        for plane in 0..<CVPixelBufferGetPlaneCount(buffer) {
            memset(CVPixelBufferGetBaseAddressOfPlane(buffer, plane), Int32(byte),
                   CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane))
        }
    } else {
        memset(CVPixelBufferGetBaseAddress(buffer), Int32(byte),
               CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
    }
}

@Test(arguments: [kCVPixelFormatType_32BGRA, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                  kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
func anEmptyFrameHasNoGrid(format: OSType) throws {
    let buffer = try makeBuffer(format)
    fill(buffer, with: 128)
    let analysis = try RubikCore.analyzeFrame(buffer, rotation: 90, guide: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
    #expect(analysis.quality.contains(.noGrid))
    #expect(!analysis.isUsable)
    #expect(analysis.corners.isEmpty && analysis.cells.isEmpty)
    #expect(abs(analysis.brightness - 0.5) < 0.1)
}

@Test func unsupportedFormatsAndArgumentsThrow() throws {
    let rgb = try makeBuffer(kCVPixelFormatType_24RGB)
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.analyzeFrame(rgb) }
    let bgra = try makeBuffer(kCVPixelFormatType_32BGRA)
    #expect(throws: RubikCoreError.invalidArgument) { try RubikCore.analyzeFrame(bgra, rotation: 45) }
    #expect(throws: RubikCoreError.invalidArgument) {
        try RubikCore.analyzeFrame(bgra, guide: CGRect(x: 0.5, y: 0, width: 0.8, height: 1))
    }
}

@Test func qualityFlagsMatchTheCHeader() {
    #expect(FrameQuality.noGrid.rawValue == 1)
    #expect(FrameQuality.skewed.rawValue == 64)
    let all: FrameQuality = [.noGrid, .lowLight, .glare, .blur, .clipped, .tooSmall, .skewed]
    #expect(all.rawValue == 127)
}
