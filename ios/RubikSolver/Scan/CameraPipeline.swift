import AVFoundation
import CoreGraphics
import RubikCore
import os

/// Lets through at most one frame per `interval` seconds of presentation time, so analysis
/// runs at a steady rate however fast the camera delivers (TDD §7.1 step 6: throttle
/// analysis independently of the preview).
struct AnalysisGate: Sendable {
    let interval: Double
    private var last: Double?

    init(interval: Double) { self.interval = interval }

    /// Whether to analyse the frame shown at `time` (seconds). Frames from the past (a
    /// restarted session) reset the gate. Allows 10% early, so timestamp jitter at 30 fps
    /// does not turn every other frame into every third.
    mutating func admit(_ time: Double) -> Bool {
        if let last, time >= last, time - last < interval * 0.9 { return false }
        last = time
        return true
    }
}

/// Counters of what happened to camera frames, safe to update from the camera queues and
/// read from anywhere (S3-06 soak: no frame may be dropped for lack of buffers).
final class CameraStats: Sendable {
    struct Snapshot: Equatable, Sendable {
        var received = 0          // frames delivered to the analysis queue
        var analysed = 0          // frames handed to RubikCore.analyzeFrame
        var skipped = 0           // frames the gate let pass by
        var droppedLate = 0       // dropped by AVFoundation because analysis was still busy
        var droppedOutOfBuffers = 0 // dropped because buffers were held too long: a leak
        var droppedOther = 0
        var inFlight = 0          // frames inside the delegate call right now
        var maxInFlight = 0
        var analysisMilliseconds: [Double] = []  // the last 600 analyses
    }

    private let state = OSAllocatedUnfairLock(initialState: Snapshot())

    var snapshot: Snapshot { state.withLock { $0 } }
    func update(_ change: @Sendable (inout Snapshot) -> Void) { state.withLock { change(&$0) } }
    func reset() { state.withLock { $0 = Snapshot() } }
}

/// The scan camera (S3-06, TDD §7.1 step 6): the back wide camera at 1080p and up to 30 fps,
/// a serial analysis queue that discards late frames, analysis throttled by `AnalysisGate`,
/// exposure, white balance and focus lock for capture, the torch, and the session's
/// lifecycle. Pixel buffers are only used inside the delegate call, never kept: results
/// leave the queue as `FrameAnalysis` values.
///
/// Threading: session configuration and start/stop run on `sessionQueue`; frames arrive
/// and are analysed on `analysisQueue`. Callbacks are delivered on the main actor.
final class CameraPipeline: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum State: Equatable, Sendable {
        case idle
        case running
        case interrupted
        case unauthorized
        case unavailable(String)
    }

    struct Update: Sendable {
        let analysis: FrameAnalysis
        let milliseconds: Double
    }

    /// The scan guide: a centred square, as fractions of the upright 1080x1920 frame.
    static let scanGuide = CGRect(x: 0.1, y: 0.5 - 0.45 / 2, width: 0.8, height: 0.45)

    /// Receives each analysed frame on the analysis queue, synchronously, right after its
    /// analysis: the buffer, the analysis, the rotation analysis used (clockwise degrees that
    /// turn the buffer upright) and the presentation time in seconds (host clock). The buffer
    /// is valid only during the call: copy what is needed, never keep it (S3-06: a held
    /// buffer starves the camera). Used by the Debug scan recorder (S3-05).
    typealias FrameTap = @Sendable (_ buffer: CVPixelBuffer, _ analysis: FrameAnalysis, _ rotation: Int,
                                    _ time: Double) -> Void

    /// The camera's capture settings at one moment (scan recordings, S3-05).
    struct CaptureSettings: Equatable, Sendable {
        var iso: Double = 0
        var exposureMilliseconds: Double = 0
        /// Device white balance gains R, G, B.
        var whiteBalance: [Double] = [1, 1, 1]
        var lensPosition: Double = 0
        var torch = false
        /// Exposure, white balance and focus locked by `lockCapture`.
        var locked = false
    }

    /// Called on the main actor for each analysed frame.
    @MainActor var onUpdate: ((Update) -> Void)?
    /// Called on the main actor when the state changes.
    @MainActor var onState: ((State) -> Void)?

    let stats = CameraStats()
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "scan.camera.session")
    private let analysisQueue = DispatchQueue(label: "scan.camera.analysis", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    // Session-queue state.
    private var device: AVCaptureDevice?
    private var configured = false
    private var observers: [NSObjectProtocol] = []
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var captureLocked = false
    private let torch = OSAllocatedUnfairLock(initialState: false)
    // Analysis-queue state.
    private var gate = AnalysisGate(interval: 1.0 / 15)
    // Read on the analysis queue, written from the main actor.
    private struct Settings {
        var guide: CGRect?
        var rotation = 90
        var tap: FrameTap?
    }
    private let settings = OSAllocatedUnfairLock(initialState: Settings())

    /// The guide region in the upright image (fractions), or nil for the whole frame.
    func setGuide(_ guide: CGRect?) { settings.withLock { $0.guide = guide } }

    /// Installs (or with nil removes) the frame tap; see `FrameTap`.
    func setFrameTap(_ tap: FrameTap?) { settings.withLock { $0.tap = tap } }

    /// The current capture settings, read on the session queue; nil before the camera is
    /// configured.
    func captureSettings() async -> CaptureSettings? {
        await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                guard let device else { return continuation.resume(returning: nil) }
                let gains = device.deviceWhiteBalanceGains
                continuation.resume(returning: CaptureSettings(
                    iso: Double(device.iso), exposureMilliseconds: device.exposureDuration.seconds * 1000,
                    whiteBalance: [Double(gains.redGain), Double(gains.greenGain), Double(gains.blueGain)],
                    lensPosition: Double(device.lensPosition), torch: device.hasTorch && device.torchMode == .on,
                    locked: captureLocked))
            }
        }
    }

    /// Whether the camera has a torch (known once the camera has started).
    var hasTorch: Bool { torch.withLock { $0 } }

    func start() {
        sessionQueue.async { [self] in
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: break
            case .notDetermined:
                sessionQueue.suspend()
                AVCaptureDevice.requestAccess(for: .video) { [self] _ in sessionQueue.resume() }
                sessionQueue.async { [self] in start() }
                return
            default:
                publish(.unauthorized)
                return
            }
            if !configured, let problem = configure() {
                publish(.unavailable(problem))
                return
            }
            gate = AnalysisGate(interval: gate.interval)
            if !session.isRunning { session.startRunning() }
            publish(session.isRunning ? .running : .unavailable("the session did not start"))
        }
    }

    /// Stops the camera (leaving the scan screen, going to the background). The torch goes
    /// off with it. `drained` runs on the main actor once the session has stopped and the
    /// frame being analysed, if any, has finished.
    func stop(drained: (@MainActor @Sendable () -> Void)? = nil) {
        sessionQueue.async { [self] in
            if let device, device.hasTorch, device.torchMode != .off, (try? device.lockForConfiguration()) != nil {
                device.torchMode = .off
                device.unlockForConfiguration()
            }
            if session.isRunning { session.stopRunning() }
            analysisQueue.sync {}  // frames are delivered on this serial queue
            publish(.idle)
            if let drained { Task { @MainActor in drained() } }
        }
    }

    /// Fixes exposure, white balance and focus at their current values, so the faces of one
    /// scan are captured under the same settings (TDD §7.1 step 3). `unlockCapture` returns
    /// to continuous automatic adjustment.
    func lockCapture() { adjust(locked: true) }
    func unlockCapture() { adjust(locked: false) }

    /// Switches the torch; ignored where there is none.
    func setTorch(_ on: Bool) {
        sessionQueue.async { [self] in
            guard let device, device.hasTorch, device.isTorchAvailable, (try? device.lockForConfiguration()) != nil else { return }
            if on { try? device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel) } else { device.torchMode = .off }
            device.unlockForConfiguration()
        }
    }

    // MARK: Configuration (session queue)

    private func configure() -> String? {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            return "no back camera"
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
            return "the camera cannot be opened"
        }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: analysisQueue)
        guard session.canAddOutput(output) else { return "frames cannot be read" }
        session.addOutput(output)
        if (try? camera.lockForConfiguration()) != nil {
            let thirty = CMTime(value: 1, timescale: 30)
            if camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 }) {
                camera.activeVideoMinFrameDuration = thirty
                camera.activeVideoMaxFrameDuration = thirty
            }
            if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .near }
            camera.unlockForConfiguration()
        }
        device = camera
        let hasTorch = camera.hasTorch
        torch.withLock { $0 = hasTorch }
        // The angle that levels the camera's buffers follows how the phone is held; analysis
        // turns the frame by it instead of rotating every buffer.
        let coordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) {
            [settings] coordinator, _ in
            let degrees = Int(coordinator.videoRotationAngleForHorizonLevelCapture.rounded())
            settings.withLock { $0.rotation = ((degrees % 360) + 360) % 360 / 90 * 90 }
        }
        rotationCoordinator = coordinator
        configured = true
        observe()
        return nil
    }

    private func adjust(locked: Bool) {
        sessionQueue.async { [self] in
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let exposure: AVCaptureDevice.ExposureMode = locked ? .locked : .continuousAutoExposure
            if device.isExposureModeSupported(exposure) { device.exposureMode = exposure }
            let balance: AVCaptureDevice.WhiteBalanceMode = locked ? .locked : .continuousAutoWhiteBalance
            if device.isWhiteBalanceModeSupported(balance) { device.whiteBalanceMode = balance }
            let focus: AVCaptureDevice.FocusMode = locked ? .locked : .continuousAutoFocus
            if device.isFocusModeSupported(focus) { device.focusMode = focus }
            captureLocked = locked
        }
    }

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session,
                                            queue: nil) { [weak self] _ in self?.publish(.interrupted) })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session,
                                            queue: nil) { [weak self] _ in self?.publish(.running) })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session,
                                            queue: nil) { [weak self] note in
            // After a media-services reset the session can simply be started again.
            guard let self else { return }
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            if error?.code == .mediaServicesWereReset {
                sessionQueue.async { [self] in
                    session.startRunning()
                    publish(session.isRunning ? .running : .unavailable("the camera stopped"))
                }
            } else {
                publish(.unavailable(error?.localizedDescription ?? "the camera stopped"))
            }
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func publish(_ state: State) {
        Task { @MainActor [weak self] in self?.onState?(state) }
    }

    // MARK: Frames (analysis queue)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        stats.update { $0.received += 1 }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard gate.admit(time), let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            stats.update { $0.skipped += 1 }
            return
        }
        stats.update {
            $0.inFlight += 1
            $0.maxInFlight = max($0.maxInFlight, $0.inFlight)
        }
        defer { stats.update { $0.inFlight -= 1 } }
        let (guide, rotation, tap) = settings.withLock { ($0.guide, $0.rotation, $0.tap) }
        let clock = ContinuousClock()
        let started = clock.now
        guard let analysis = try? RubikCore.analyzeFrame(buffer, rotation: rotation, guide: guide) else { return }
        let elapsed = started.duration(to: clock.now)
        let milliseconds = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        stats.update {
            $0.analysed += 1
            $0.analysisMilliseconds.append(milliseconds)
            if $0.analysisMilliseconds.count > 600 { $0.analysisMilliseconds.removeFirst() }
        }
        tap?(buffer, analysis, rotation, time)
        let update = Update(analysis: analysis, milliseconds: milliseconds)
        Task { @MainActor [weak self] in self?.onUpdate?(update) }
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let reason = CMGetAttachment(sampleBuffer, key: kCMSampleBufferAttachmentKey_DroppedFrameReason, attachmentModeOut: nil)
            as? String
        let late = reason == (kCMSampleBufferDroppedFrameReason_FrameWasLate as String)
        let outOfBuffers = reason == (kCMSampleBufferDroppedFrameReason_OutOfBuffers as String)
        stats.update {
            if late { $0.droppedLate += 1 } else if outOfBuffers { $0.droppedOutOfBuffers += 1 } else { $0.droppedOther += 1 }
        }
    }
}
