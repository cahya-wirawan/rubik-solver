import RubikCore
import SwiftUI
import UIKit

/// The Scan screen (TDD §2.3, §7.1, S3-07): live preview with the guide square, the live
/// tentative colours with glyphs, a one-line prompt for the frame's problem, the coach for
/// the next face, the net filling as faces are captured, the torch and the shutter. When all
/// six faces are in, the core builds the state and the draft goes to review.
struct ScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(ScanModel.autoCaptureKey) private var autoCapture = true
    @State private var primed = false

    @State private var camera: ScanCamera = ScanView.makeCamera()
    @State private var cameraState: CameraPipeline.State = .idle
    @State private var torch = false
    @State private var duplicate = false
    @State private var guide = CameraPipeline.scanGuide

    private var scan: ScanModel { model.scan }

    static func makeCamera() -> ScanCamera {
        #if DEBUG
        if let simulated = SimulatedScanCamera.fromLaunchArguments() { return simulated }
        #endif
        return LiveScanCamera()
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            Group {
                if camera.needsPermission && !primed {
                    priming(landscape: landscape)
                } else if case .unauthorized = cameraState {
                    cameraOff(title: Strings.scanCameraOffTitle, body: Strings.scanCameraOffBody, settings: true)
                } else if case .unavailable = cameraState {
                    cameraOff(title: nil, body: Strings.scanCameraUnavailable)
                } else if landscape {
                    HStack(spacing: Tokens.Spacing.unit * 2) {
                        cameraArea(landscape: true).frame(width: geometry.size.height)
                        ScrollView { controls }
                    }
                } else {
                    VStack(spacing: Tokens.Spacing.unit * 2) {
                        cameraArea(landscape: false).frame(height: min(geometry.size.width, geometry.size.height * 0.55))
                        ScrollView { controls }
                    }
                }
            }
            .onAppear { if !camera.needsPermission { start(landscape: landscape) } }
            .onChange(of: landscape) { _, now in
                camera.stop()
                start(landscape: now)
            }
        }
        .navigationTitle(Text(Strings.scanTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(Strings.editorBack) { model.leaveEntry() }
                    .accessibilityIdentifier("scan.close")
            }
        }
        .onDisappear { stopCamera() }
        .onChange(of: scenePhase) { _, phase in
            guard !camera.needsPermission || primed else { return }
            if phase == .active { camera.start(guide: guide) } else { stopCamera() }
        }
        .onAppear { scan.autoCapture = autoCapture }
        .onChange(of: autoCapture) { _, on in scan.autoCapture = on }
    }

    // MARK: Camera

    private func start(landscape: Bool) {
        // A centred square of 0.8 of the frame's short side, in fractions of the upright frame
        // (9:16 in portrait, 16:9 in landscape).
        let short: CGFloat = 0.8, long = 0.8 * 9 / 16
        guide = landscape ? CGRect(x: 0.5 - long / 2, y: 0.1, width: long, height: short)
            : CGRect(x: 0.1, y: 0.5 - long / 2, width: short, height: long)
        camera.onFrame = { analysis in
            scan.receive(analysis)
            if scan.shouldAutoCapture { capture() }
        }
        camera.onState = { cameraState = $0 }
        #if DEBUG
        (camera as? SimulatedScanCamera)?.face = { [scan] in scan.currentFace }
        (camera as? SimulatedScanCamera)?.retaking = { [scan] in scan.retaking != nil }
        #endif
        camera.start(guide: guide)
    }

    private func stopCamera() {
        camera.lock(false)
        camera.stop()
        torch = false
    }

    private func cameraArea(landscape: Bool) -> some View {
        ZStack(alignment: .bottom) {
            Group {
                if let session = camera.session {
                    CameraPreview(session: session)
                } else {
                    Tokens.Colors.cubeBody
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(Strings.scanPreviewA11y(scan.prompt.map { String(localized: $0.text) } ?? "")))
            ScanOverlay(guide: guide, imageAspect: landscape ? 16.0 / 9 : 9.0 / 16,
                        corners: scan.latest?.corners ?? [], letters: scan.livePreview?.letters,
                        usable: scan.latest?.isUsable == true)
        }
        .clipped()
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: Tokens.Spacing.unit * 2) {
            // Under the camera rather than over it, so it can grow with Dynamic Type.
            if let prompt = scan.prompt, !scan.isComplete {
                Text(prompt.text)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Tokens.Colors.textPrimary)
                    .padding(.horizontal, Tokens.Spacing.unit * 2)
                    .padding(.vertical, Tokens.Spacing.unit)
                    .frame(maxWidth: .infinity)
                    .background(Tokens.Colors.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
                    .accessibilityIdentifier("scan.prompt.\(prompt.id)")
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if duplicate {
                Text(Strings.scanDuplicate)
                    .foregroundStyle(Tokens.Colors.error)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("scan.duplicate")
                Button {
                    duplicate = false
                    scan.reset()
                    model.saveScan()
                    camera.lock(false)
                } label: { Text(Strings.scanRestart).frame(minHeight: 44) }
                    .prominentButton()
                    .accessibilityIdentifier("scan.restart")
            } else if let face = scan.currentFace, scan.retaking != nil {
                Text(Strings.scanRetakeStep)
                    .font(.headline)
                    .accessibilityIdentifier("scan.step")
                retakeCoach(for: face)
            } else if let face = scan.currentFace {
                Text(Strings.scanStep(scan.step + 1))
                    .font(.headline)
                    .accessibilityIdentifier("scan.step")
                coach(for: face)
            }
            CubeNetView(facelets: scan.netFacelets, stickerSize: 16, selectedFace: scan.currentFace)
                .accessibilityIdentifier("scan.net")
            HStack(spacing: Tokens.Spacing.unit * 2) {
                if camera.hasTorch {
                    Button {
                        torch.toggle()
                        camera.setTorch(torch)
                    } label: {
                        Label { Text(torch ? Strings.scanTorchOff : Strings.scanTorchOn) }
                            icon: { Image(systemName: torch ? "flashlight.on.fill" : "flashlight.off.fill") }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scan.torch")
                }
                if scan.step > 0 && !duplicate {
                    Button { scan.undoLast() } label: {
                        Label { Text(Strings.scanRecapture) } icon: { Image(systemName: "arrow.uturn.backward") }
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scan.recapture")
                }
                Button(action: capture) {
                    Label { Text(Strings.scanCapture) } icon: { Image(systemName: "camera.circle.fill") }
                        .frame(minHeight: 44)
                }
                .prominentButton()
                .disabled(!scan.canCapture)
                .accessibilityIdentifier("scan.capture")
            }
        }
        .padding(Tokens.Spacing.unit * 2)
        .frame(maxWidth: .infinity)
    }

    private func coach(for face: FaceLetter) -> some View {
        let (text, symbol): (LocalizedStringResource, String) = switch face {
        case .f: (Strings.scanCoachFront, "cube")
        case .u: (Strings.scanCoachUp, "arrow.down")
        case .d: (Strings.scanCoachDown, "arrow.up")
        default: (Strings.scanCoachSide, "rotate.left")
        }
        return VStack(spacing: Tokens.Spacing.unit) {
            HStack(alignment: .top, spacing: Tokens.Spacing.unit * 1.5) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(Tokens.Colors.accent)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
            Text(Strings.scanCoachLayers)
                .font(.footnote)
                .foregroundStyle(Tokens.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("scan.coach.\(face.rawValue)")
    }

    /// Rescanning one face from review: which centre to show and which one goes on top, as
    /// in TDD §6's image orientation (U with B on top, D with F on top, the sides with U).
    private func retakeCoach(for face: FaceLetter) -> some View {
        let top: FaceLetter = switch face {
        case .u: .b
        case .d: .f
        default: .u
        }
        return VStack(spacing: Tokens.Spacing.unit) {
            Text(Strings.scanCoachRetake(String(localized: face.colorName), String(localized: top.colorName)))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            Text(Strings.scanCoachLayers)
                .font(.footnote)
                .foregroundStyle(Tokens.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("scan.coach.\(face.rawValue)")
    }

    private func capture() {
        guard scan.capture() else { return }
        Feedback.play(.captured)
        model.saveScan()
        // The first face fixes exposure, white balance and focus for the rest, so the faces
        // are read under the same camera settings (TDD §7.1 step 3).
        if scan.step == 1 { camera.lock(true) }
        guard scan.isComplete else { return }
        do {
            let state = try scan.buildState()
            if !state.duplicateCentreFaces.isEmpty {
                duplicate = true
                return
            }
            stopCamera()
            model.finishScan(state)
        } catch {
            scan.reset()
        }
    }

    // MARK: Camera off

    private func cameraOff(title: LocalizedStringResource?, body: LocalizedStringResource,
                           settings: Bool = false) -> some View {
        VStack(spacing: Tokens.Spacing.unit * 2) {
            Image(systemName: "video.slash").font(.largeTitle).foregroundStyle(Tokens.Colors.textSecondary)
                .accessibilityHidden(true)
            if let title { Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center) }
            Text(body).multilineTextAlignment(.center).foregroundStyle(Tokens.Colors.textSecondary)
            Button { model.switchScanToEditor() } label: { Text(Strings.solveEntryEditor).frame(minHeight: 44) }
                .prominentButton()
                .accessibilityIdentifier("scan.enterColours")
            if settings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button { openURL(url) } label: { Text(Strings.scanCameraSettings).frame(minHeight: 44) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scan.openSettings")
            }
        }
        .padding(Tokens.Spacing.unit * 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ScanView {
    /// Before the system camera prompt: one sentence on what happens to the pictures (TDD
    /// §2.2), then the prompt. Entering colours by hand stays one tap away.
    fileprivate func priming(landscape: Bool) -> some View {
        VStack(spacing: Tokens.Spacing.unit * 2) {
            Image(systemName: "camera.viewfinder").font(.largeTitle).foregroundStyle(Tokens.Colors.accent)
                .accessibilityHidden(true)
            Text(Strings.scanPrimingTitle).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            Text(Strings.scanPrimingBody).multilineTextAlignment(.center).foregroundStyle(Tokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                primed = true
                start(landscape: landscape)
            } label: { Text(Strings.scanPrimingContinue).frame(minHeight: 44) }
                .prominentButton()
                .accessibilityIdentifier("scan.priming.continue")
            Button { model.switchScanToEditor() } label: { Text(Strings.solveEntryEditor).frame(minHeight: 44) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("scan.priming.enterColours")
        }
        .padding(Tokens.Spacing.unit * 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The guide square, the detected grid and the live tentative colours with glyphs, drawn
/// over a camera image of `imageAspect` (width / height) that fills the view (aspect fill).
struct ScanOverlay: View {
    let guide: CGRect
    let imageAspect: CGFloat
    let corners: [CGPoint]
    let letters: [Character]?
    let usable: Bool

    var body: some View {
        GeometryReader { geometry in
            let frame = Self.imageFrame(aspect: imageAspect, in: geometry.size)
            let point = { (p: CGPoint) in CGPoint(x: frame.minX + p.x * frame.width, y: frame.minY + p.y * frame.height) }
            Path { path in
                path.addRoundedRect(in: CGRect(origin: point(guide.origin),
                                               size: CGSize(width: guide.width * frame.width, height: guide.height * frame.height)),
                                    cornerSize: CGSize(width: 12, height: 12))
            }
            .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            if corners.count == 4 {
                let quad = corners.map(point)
                Path { path in
                    path.addLines(quad)
                    path.closeSubpath()
                }
                .stroke(usable ? Tokens.Colors.accent : .white.opacity(0.6), lineWidth: 3)
                if let letters, letters.count == 9 {
                    let side = hypot(quad[1].x - quad[0].x, quad[1].y - quad[0].y) / 3
                    ForEach(0..<9, id: \.self) { k in
                        StickerView(letter: letters[k], size: max(16, side * 0.45), showGlyph: true)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .position(Self.cellCentre(quad, row: k / 3, column: k % 3))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where an image of `aspect` lands when it fills `size` (aspect fill, centred).
    static func imageFrame(aspect: CGFloat, in size: CGSize) -> CGRect {
        let scale = max(size.width / aspect, size.height)
        let width = aspect * scale, height = scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// The centre of a grid cell, interpolated between the four corners (top-left, top-right,
    /// bottom-right, bottom-left).
    static func cellCentre(_ q: [CGPoint], row: Int, column: Int) -> CGPoint {
        let u = (CGFloat(column) + 0.5) / 3, v = (CGFloat(row) + 0.5) / 3
        let x = (1 - u) * (1 - v) * q[0].x + u * (1 - v) * q[1].x + u * v * q[2].x + (1 - u) * v * q[3].x
        let y = (1 - u) * (1 - v) * q[0].y + u * (1 - v) * q[1].y + u * v * q[2].y + (1 - u) * v * q[3].y
        return CGPoint(x: x, y: y)
    }
}
