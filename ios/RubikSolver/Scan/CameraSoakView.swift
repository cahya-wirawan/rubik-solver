#if DEBUG
import AVFoundation
import Combine
import RubikCore
import SwiftUI
import UIKit

/// Developer screen for the camera pipeline (S3-06): live preview with the guide region, the
/// last analysis, the frame counters, and a timed soak. A soak passes when no frame was
/// dropped for lack of buffers (the sign of a held pixel buffer), no frame is still in the
/// analysis call afterwards, and memory does not grow. Its report goes to
/// Documents/camera-soak.json. Debug builds only; not localized.
///
/// Launch with `-camera-soak MINUTES` to open it and start a soak at once.
struct CameraSoakView: View {
    var autostartMinutes: Double?

    @Environment(\.scenePhase) private var scenePhase
    @State private var pipeline = CameraPipeline()
    @State private var cameraState: CameraPipeline.State = .idle
    @State private var last: CameraPipeline.Update?
    @State private var stats = CameraStats.Snapshot()
    @State private var soak: Soak?
    @State private var torch = false
    @State private var locked = false

    /// The guide: a centred square, as fractions of the upright 1080x1920 frame.
    static let guide = CGRect(x: 0.1, y: 0.5 - 0.45 / 2, width: 0.8, height: 0.45)

    struct Soak {
        var minutes: Double
        var started = Date()
        var baselineMemory: Double?
        var result: String?
        var interrupted = false
    }

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                CameraPreview(session: pipeline.session)
                GuideOverlay(guide: Self.guide, analysis: last?.analysis)
            }
            .frame(maxHeight: .infinity)
            .clipped()
            stateText.font(.caption.monospaced()).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button(soak == nil || soak?.result != nil ? "Soak 10 min" : "Stop soak") {
                    if soak == nil || soak?.result != nil { startSoak(minutes: 10) } else { finishSoak(early: true) }
                }
                Button(torch ? "Torch off" : "Torch on") {
                    torch.toggle()
                    pipeline.setTorch(torch)
                }
                .disabled(!pipeline.hasTorch)
                Button(locked ? "Unlock AE/AWB" : "Lock AE/AWB") {
                    locked.toggle()
                    locked ? pipeline.lockCapture() : pipeline.unlockCapture()
                }
            }
            .buttonStyle(.bordered)
            .padding(.bottom, 8)
        }
        .navigationTitle("Camera pipeline")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            pipeline.setGuide(Self.guide)
            pipeline.onUpdate = { last = $0 }
            pipeline.onState = { cameraState = $0 }
            pipeline.start()
            UIApplication.shared.isIdleTimerDisabled = true
            if let autostartMinutes { startSoak(minutes: autostartMinutes) }
        }
        .onDisappear {
            pipeline.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            // TDD §7.1 step 6: the camera stops when the app leaves the foreground.
            if phase == .active {
                pipeline.start()
            } else {
                pipeline.stop()
                soak?.interrupted = soak?.result == nil
            }
        }
        .onReceive(ticker) { _ in tick() }
    }

    private var stateText: Text {
        let s = stats
        let ms = s.analysisMilliseconds.sorted()
        func pct(_ p: Double) -> String { ms.isEmpty ? "-" : String(format: "%.1f", ms[Int(p * Double(ms.count - 1))]) }
        let quality = last.map { describe($0.analysis.quality) } ?? "-"
        var lines = [
            "camera \(cameraState)  quality \(quality)",
            "received \(s.received)  analysed \(s.analysed)  skipped \(s.skipped)",
            "dropped late \(s.droppedLate)  out of buffers \(s.droppedOutOfBuffers)  other \(s.droppedOther)",
            "in flight \(s.inFlight) (max \(s.maxInFlight))  analysis p50 \(pct(0.5)) p95 \(pct(0.95)) ms",
            String(format: "memory %.1f MB", Self.memoryMegabytes()),
        ]
        if let soak {
            let elapsed = Date().timeIntervalSince(soak.started)
            lines.append(soak.result ?? String(format: "soak %.0f / %.0f s%@", elapsed, soak.minutes * 60,
                                                soak.interrupted ? " (interrupted)" : ""))
        }
        return Text(lines.joined(separator: "\n"))
    }

    private func describe(_ quality: FrameQuality) -> String {
        if quality.isEmpty { return "usable" }
        let names: [(FrameQuality, String)] = [(.noGrid, "no grid"), (.lowLight, "low light"), (.glare, "glare"),
                                               (.blur, "blur"), (.clipped, "clipped"), (.tooSmall, "too small"),
                                               (.skewed, "skewed")]
        return names.filter { quality.contains($0.0) }.map(\.1).joined(separator: ", ")
    }

    private func startSoak(minutes: Double) {
        pipeline.stats.reset()
        soak = Soak(minutes: minutes)
    }

    private func tick() {
        stats = pipeline.stats.snapshot
        guard var current = soak, current.result == nil else { return }
        let elapsed = Date().timeIntervalSince(current.started)
        // Memory baseline after a minute, once the session and caches have settled.
        if current.baselineMemory == nil, elapsed >= min(60, current.minutes * 30) {
            current.baselineMemory = Self.memoryMegabytes()
            soak = current
        }
        if elapsed >= current.minutes * 60 { finishSoak(early: false) }
    }

    private func finishSoak(early: Bool) {
        guard let running = soak else { return }
        // Memory while the camera still runs: stopping frees its capture buffers, which
        // would hide a leak of the same size.
        let memory = Self.memoryMegabytes()
        // Read the counters only once the session has stopped and the last frame is analysed.
        pipeline.stop { @MainActor in
            var current = running
            let s = pipeline.stats.snapshot
            let growth = current.baselineMemory.map { memory - $0 } ?? 0
            let ms = s.analysisMilliseconds.sorted()
            let elapsed = Date().timeIntervalSince(current.started)
            let passed = !early && !current.interrupted && s.analysed > 0 && s.droppedOutOfBuffers == 0
                && s.inFlight == 0 && growth < 20
            let report: [String: Any] = [
                "passed": passed, "seconds": Int(elapsed), "early": early, "interrupted": current.interrupted,
                "received": s.received, "analysed": s.analysed, "skipped": s.skipped,
                "droppedLate": s.droppedLate, "droppedOutOfBuffers": s.droppedOutOfBuffers,
                "droppedOther": s.droppedOther, "inFlightAfterStop": s.inFlight, "maxInFlight": s.maxInFlight,
                "analysisP50Ms": ms.isEmpty ? 0 : ms[ms.count / 2],
                "analysisP95Ms": ms.isEmpty ? 0 : ms[Int(0.95 * Double(ms.count - 1))],
                "memoryBaselineMB": current.baselineMemory ?? 0, "memoryEndMB": memory, "memoryGrowthMB": growth,
                "device": UIDevice.current.model, "system": UIDevice.current.systemVersion,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
               let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? data.write(to: folder.appendingPathComponent("camera-soak.json"))
            }
            current.result = String(format: "soak %@: %d s, %d analysed, %d out of buffers, %.1f MB growth",
                                    passed ? "PASSED" : "FAILED", Int(elapsed), s.analysed,
                                    s.droppedOutOfBuffers, growth)
            soak = current
            pipeline.start()
        }
    }

    /// The app's physical memory footprint, as Xcode's memory gauge shows it.
    static func memoryMegabytes() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// The camera preview, levelled by the device's rotation coordinator.
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var coordinator: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        if let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.previewLayer)
            view.coordinator = coordinator
            view.observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                [weak view] coordinator, _ in
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { view?.previewLayer.connection?.videoRotationAngle = angle }
            }
        }
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

/// The guide square and the detected grid, for a portrait 9:16 frame filling the view.
private struct GuideOverlay: View {
    let guide: CGRect
    let analysis: FrameAnalysis?

    var body: some View {
        GeometryReader { geometry in
            let frame = imageFrame(in: geometry.size)
            Path { path in
                path.addRect(CGRect(x: frame.minX + guide.minX * frame.width, y: frame.minY + guide.minY * frame.height,
                                    width: guide.width * frame.width, height: guide.height * frame.height))
            }
            .stroke(.white.opacity(0.8), lineWidth: 2)
            if let corners = analysis?.corners, corners.count == 4 {
                Path { path in
                    path.addLines(corners.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) })
                    path.closeSubpath()
                }
                .stroke(analysis?.isUsable == true ? .green : .yellow, lineWidth: 3)
            }
        }
    }

    /// Where a 9:16 image lands when it fills `size` (aspect fill, centred).
    private func imageFrame(in size: CGSize) -> CGRect {
        let scale = max(size.width / 9, size.height / 16)
        let width = 9 * scale, height = 16 * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}
#endif
