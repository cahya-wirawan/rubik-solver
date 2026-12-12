#if DEBUG
import CoreVideo
import Foundation
import RubikCore
import os

/// Collects one burst of analysed frames through the camera pipeline's frame tap (S3-05).
/// `take` runs on the analysis queue and only copies the guide crop out of the buffer; the
/// compression and the file write run on `writeQueue`, so the camera never waits for them.
final class BurstCollector: Sendable {
    enum Failure: Error, Equatable {
        case timedOut
        case unsupportedFrame
        case writeFailed(String)
    }

    private struct State {
        var taken = 0
        var frames: [RecordedFrame?]
        var written = 0
        var finished = false
        var continuation: CheckedContinuation<[RecordedFrame], Error>?
        var result: Result<[RecordedFrame], Error>?
    }

    let face: Character
    let condition: String
    let count: Int
    let directory: URL
    let sessionStart: Double
    let guide: CGRect
    private let state: OSAllocatedUnfairLock<State>
    private static let writeQueue = DispatchQueue(label: "scan.recorder.write", qos: .userInitiated)

    init(face: Character, condition: String, count: Int = RecordingFormat.burstLength, directory: URL,
         sessionStart: Double, guide: CGRect) {
        self.face = face
        self.condition = condition
        self.count = count
        self.directory = directory
        self.sessionStart = sessionStart
        self.guide = guide
        state = OSAllocatedUnfairLock(initialState: State(frames: Array(repeating: nil, count: count)))
    }

    /// The frame tap: called on the analysis queue with a buffer valid only during the call.
    func take(_ buffer: CVPixelBuffer, analysis: FrameAnalysis, rotation: Int, time: Double) {
        let index: Int? = state.withLock { s in
            guard !s.finished, s.taken < count else { return nil }
            s.taken += 1
            return s.taken - 1
        }
        guard let index else { return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let crop = RecordingFormat.crop(width: width, height: height, rotation: rotation, guide: guide)
        guard let packed = RecordingFormat.packNV12(buffer, crop: crop) else {
            return finish(.failure(Failure.unsupportedFrame))
        }
        let colour = RecordingFormat.colourDescription(of: buffer)
        let file = RecordingFormat.fileName(face: face, condition: condition, index: index)
        let frame = RecordedFrame(
            file: file, time: ((time - sessionStart) * 1000).rounded() / 1000, width: crop.width, height: crop.height,
            source: .init(width: width, height: height, crop: crop.array), rotation: rotation, mirrored: false,
            range: colour.range, matrix: colour.matrix,
            live: .init(quality: Int(analysis.quality.rawValue), gridFound: !analysis.corners.isEmpty))
        let url = directory.appendingPathComponent(file)
        Self.writeQueue.async { [self] in
            do {
                try RecordingFormat.deflate(packed).write(to: url, options: .atomic)
            } catch {
                return finish(.failure(Failure.writeFailed(error.localizedDescription)))
            }
            let all: [RecordedFrame]? = state.withLock { s in
                s.frames[index] = frame
                s.written += 1
                return s.written == count ? s.frames.compactMap { $0 } : nil
            }
            if let all { finish(.success(all)) }
        }
    }

    /// The burst's frames once all are on disk; throws `Failure.timedOut` after `timeout`.
    func frames(timeout: Duration = .seconds(5)) async throws -> [RecordedFrame] {
        let timer = Task { [self] in
            try await Task.sleep(for: timeout)
            finish(.failure(Failure.timedOut))
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            let ready: Result<[RecordedFrame], Error>? = state.withLock { s in
                if let result = s.result { return result }
                s.continuation = continuation
                return nil
            }
            if let ready { continuation.resume(with: ready) }
        }
    }

    private func finish(_ result: Result<[RecordedFrame], Error>) {
        let continuation: CheckedContinuation<[RecordedFrame], Error>? = state.withLock { s in
            guard !s.finished else { return nil }
            s.finished = true
            s.result = result
            defer { s.continuation = nil }
            return s.continuation
        }
        continuation?.resume(with: result)
    }
}
#endif
