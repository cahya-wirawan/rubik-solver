import CRubikCore
import CoreGraphics
import CoreVideo

/// Why a camera frame is not good enough to capture (TDD §2.2, §7.1). Empty: usable.
public struct FrameQuality: OptionSet, Hashable, Sendable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// No 3×3 sticker grid in the guide region.
    public static let noGrid = FrameQuality(rawValue: Int32(RUBIK_FRAME_NO_GRID))
    /// Too dark to read colours: suggest the torch.
    public static let lowLight = FrameQuality(rawValue: Int32(RUBIK_FRAME_LOW_LIGHT))
    /// Reflections wash out at least one sticker.
    public static let glare = FrameQuality(rawValue: Int32(RUBIK_FRAME_GLARE))
    /// Out of focus or moving.
    public static let blur = FrameQuality(rawValue: Int32(RUBIK_FRAME_BLUR))
    /// The face runs past the guide region.
    public static let clipped = FrameQuality(rawValue: Int32(RUBIK_FRAME_CLIPPED))
    /// The face fills too little of the guide region.
    public static let tooSmall = FrameQuality(rawValue: Int32(RUBIK_FRAME_TOO_SMALL))
    /// The face is seen at too steep an angle.
    public static let skewed = FrameQuality(rawValue: Int32(RUBIK_FRAME_SKEWED))
}

/// Colour sample of one grid cell (the centre cell is sampled around any logo).
public struct CellSample: Equatable, Sendable {
    /// Mean CIELAB (D65): L 0–100.
    public let lab: SIMD3<Float>
    /// The same colour as sRGB 0–1, for previews.
    public let rgb: SIMD3<Float>
    /// Mean CIE76 distance of the kept pixels from `lab`: low means uniform.
    public let spread: Float
    /// Fraction of the sampled pixels kept.
    public let coverage: Float
    /// Fraction of the sampled pixels left out as glare.
    public let glare: Float

    public init(lab: SIMD3<Float>, rgb: SIMD3<Float> = .zero, spread: Float = 0, coverage: Float = 1, glare: Float = 0) {
        self.lab = lab
        self.rgb = rgb
        self.spread = spread
        self.coverage = coverage
        self.glare = glare
    }
}

/// The result of `RubikCore.analyzeFrame`: one face's grid, samples and quality.
public struct FrameAnalysis: Equatable, Sendable {
    public let quality: FrameQuality
    /// Grid corners in the upright, unmirrored image as fractions of its size: top-left,
    /// top-right, bottom-right, bottom-left as the image shows them. Empty without a grid.
    public let corners: [CGPoint]
    /// Nine samples row-major from the top-left as the upright image shows the face, or
    /// empty without a grid.
    public let cells: [CellSample]
    /// Mean luma of the guide region, 0–1.
    public let brightness: Float
    /// Edge energy relative to contrast; higher is sharper.
    public let sharpness: Float
    /// Fraction of the grid's sampled pixels that are glare.
    public let glare: Float

    public var isUsable: Bool { quality.isEmpty }

    /// An analysis made up by the caller: simulated camera frames in tests and previews.
    public init(quality: FrameQuality, corners: [CGPoint] = [], cells: [CellSample] = [], brightness: Float = 0.5,
                sharpness: Float = 1, glare: Float = 0) {
        self.quality = quality
        self.corners = corners
        self.cells = cells
        self.brightness = brightness
        self.sharpness = sharpness
        self.glare = glare
    }

    init(_ raw: rubik_frame_analysis) {
        var raw = raw
        quality = FrameQuality(rawValue: raw.quality)
        brightness = raw.brightness
        sharpness = raw.sharpness
        glare = raw.glare
        guard raw.grid_found != 0 else {
            corners = []
            cells = []
            return
        }
        corners = withUnsafeBytes(of: &raw.corners) { bytes in
            let values = bytes.bindMemory(to: Float.self)
            return (0..<4).map { CGPoint(x: CGFloat(values[$0 * 2]), y: CGFloat(values[$0 * 2 + 1])) }
        }
        cells = withUnsafeBytes(of: &raw.cells) { bytes in
            bytes.bindMemory(to: rubik_cell_sample.self).map { c in
                CellSample(lab: SIMD3(c.lab.0, c.lab.1, c.lab.2), rgb: SIMD3(c.rgb.0, c.rgb.1, c.rgb.2),
                           spread: c.spread, coverage: c.coverage, glare: c.glare)
            }
        }
    }
}

extension RubikCore {
    /// Looks for one cube face in a camera frame (TDD §7.1 step 2). Supports
    /// `kCVPixelFormatType_32BGRA` and the 4:2:0 bi-planar formats in video or full range
    /// (BT.709 if the buffer says so, else BT.601). The buffer is locked read-only for the
    /// call. Blocking but quick; call it on the camera's analysis queue, not the main thread.
    ///
    /// - Parameters:
    ///   - rotation: clockwise degrees that turn the buffer upright: 0, 90, 180 or 270.
    ///   - mirrored: the buffer is a mirror image (front camera).
    ///   - guide: the guide region in the upright image, as fractions of its size; nil for
    ///     the whole image.
    /// - Throws: `RubikCoreError.invalidArgument` for an unsupported pixel format, rotation
    ///   or guide region.
    public static func analyzeFrame(_ buffer: CVPixelBuffer, rotation: Int = 0, mirrored: Bool = false,
                                    guide: CGRect? = nil) throws -> FrameAnalysis {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            throw RubikCoreError.invalidArgument
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        var frame = rubik_frame()
        frame.width = Int32(CVPixelBufferGetWidth(buffer))
        frame.height = Int32(CVPixelBufferGetHeight(buffer))
        frame.rotation = Int32(clamping: rotation)
        frame.mirrored = mirrored ? 1 : 0
        if let guide {
            frame.roi_x = Float(guide.minX)
            frame.roi_y = Float(guide.minY)
            frame.roi_width = Float(guide.width)
            frame.roi_height = Float(guide.height)
        }
        func plane(_ index: Int, offset: Int = 0, pixelStride: Int32) -> rubik_plane {
            let isPlanar = CVPixelBufferIsPlanar(buffer)
            let base = isPlanar ? CVPixelBufferGetBaseAddressOfPlane(buffer, index) : CVPixelBufferGetBaseAddress(buffer)
            let rowBytes = isPlanar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, index) : CVPixelBufferGetBytesPerRow(buffer)
            let rows = isPlanar ? CVPixelBufferGetHeightOfPlane(buffer, index) : CVPixelBufferGetHeight(buffer)
            guard let base else { return rubik_plane() }
            return rubik_plane(data: base.assumingMemoryBound(to: UInt8.self) + offset,
                               length: max(0, rowBytes * rows - offset), row_stride: Int32(rowBytes),
                               pixel_stride: pixelStride)
        }
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_32BGRA:
            frame.format = Int32(RUBIK_PIXEL_FORMAT_BGRA8)
            frame.planes.0 = plane(0, pixelStride: 4)
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            frame.format = Int32(RUBIK_PIXEL_FORMAT_YUV420)
            frame.range = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                ? Int32(RUBIK_YUV_RANGE_FULL) : Int32(RUBIK_YUV_RANGE_VIDEO)
            let matrix = CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) as? String
            frame.matrix = matrix == (kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String)
                ? Int32(RUBIK_YUV_MATRIX_BT709) : Int32(RUBIK_YUV_MATRIX_BT601)
            frame.planes.0 = plane(0, pixelStride: 1)
            frame.planes.1 = plane(1, pixelStride: 2)            // Cb, interleaved with Cr
            frame.planes.2 = plane(1, offset: 1, pixelStride: 2) // Cr
        default:
            throw RubikCoreError.invalidArgument
        }
        var result = rubik_frame_analysis()
        try RubikCoreError.check(rubik_analyze_frame(&frame, &result))
        return FrameAnalysis(result)
    }
}
