import Combine
import RealityKit
import SwiftUI
import UIKit
import os

/// S0-06 renderer spike screen: one animated turn, one seek, and a scripted 20-move playback
/// with orbit that measures frame pacing. Results are shown on screen and logged with the
/// prefix "[RendererSpike]" so they can be read from the device console.
struct RendererSpikeView: View {
    @StateObject private var controller = RendererController()
    var autoplay = false

    var body: some View {
        VStack(spacing: 0) {
            CubeARView(controller: controller)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("3D cube")
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
                HStack {
                    Button("Turn R") { controller.turnOnce() }
                    Spacer()
                    Button("Seek to 10") { controller.seek(to: 10) }
                    Spacer()
                    Button("Play 20 + orbit") { controller.playScripted() }
                    Spacer()
                    Button("Reset") { controller.reset() }
                }
                .disabled(controller.isBusy)
                Text(controller.status)
                    .font(.footnote.monospaced())
                    .foregroundStyle(Tokens.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("renderer-status")
            }
            .padding(Tokens.Spacing.unit * 4)
            .background(Tokens.Colors.surface)
        }
        .navigationTitle("Renderer spike")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if autoplay { controller.playScripted() }
        }
    }
}

private struct CubeARView: UIViewRepresentable {
    let controller: RendererController

    func makeUIView(context: Context) -> ARView { controller.makeView() }
    func updateUIView(_ view: ARView, context: Context) {}
}

@MainActor
final class RendererController: ObservableObject {
    /// The superflip: 20 moves, the oracle's fixture sequence.
    static let script = CubeModel.Move.parse("U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2")
    static let quarterTurn: TimeInterval = 0.28
    static let halfTurn: TimeInterval = 0.40
    /// Orbit speed during the scripted playback, radians per second.
    static let orbitSpeed: Float = 0.6

    @Published private(set) var status = "Ready"
    @Published private(set) var isBusy = false
    @Published private(set) var report: FramePacingReport?

    let model = CubeModel()
    private let orbit = Entity()
    private var view: ARView?
    private var updates: Cancellable?
    private var completion: Cancellable?
    private var recording: [TimeInterval]?
    private var orbiting = false
    private let log = Logger(subsystem: "RubikSolver", category: "RendererSpike")

    func makeView() -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(Tokens.Colors.surface))

        let anchor = AnchorEntity(world: .zero)
        model.root.scale = SIMD3(repeating: 0.1)
        orbit.addChild(model.root)
        anchor.addChild(orbit)

        // Three-quarter view showing U, F, and R (TDD §3.3).
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 35
        camera.look(at: .zero, from: [0.75, 0.68, 1.0], relativeTo: nil)
        anchor.addChild(camera)

        let key = DirectionalLight()
        key.light.intensity = 2500
        key.look(at: .zero, from: [0.5, 1, 0.8], relativeTo: nil)
        anchor.addChild(key)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: .zero, from: [-0.8, 0.2, 0.4], relativeTo: nil)
        anchor.addChild(fill)

        view.scene.addAnchor(anchor)
        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.frame(event.deltaTime) }
        }
        self.view = view
        return view
    }

    private func frame(_ delta: TimeInterval) {
        recording?.append(delta)
        if orbiting {
            orbit.orientation = simd_quatf(angle: Self.orbitSpeed * Float(delta), axis: [0, 1, 0]) * orbit.orientation
        }
    }

    /// One animated quarter turn of R.
    func turnOnce() {
        isBusy = true
        animate(CubeModel.Move(face: .R, quarterTurns: 1)) { [weak self] in
            self?.isBusy = false
            self?.status = "Turned R (280 ms)"
        }
    }

    /// Jumps to the state after the first `index` moves of the script, without animation.
    func seek(to index: Int) {
        let start = DispatchTime.now()
        model.reset()
        model.apply(Array(Self.script.prefix(index)))
        let micros = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1000
        status = String(format: "Seek to move %d: %.0f µs", index, micros)
        log.info("[RendererSpike] seek to \(index): \(micros, format: .fixed(precision: 0)) us")
    }

    func reset() {
        model.reset()
        orbit.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        status = "Ready"
    }

    /// Plays the 20-move script with orbit and records every frame interval.
    func playScripted() {
        reset()
        isBusy = true
        orbiting = true
        recording = []
        status = "Playing 20 moves with orbit…"
        play(Self.script[...])
    }

    private func play(_ moves: ArraySlice<CubeModel.Move>) {
        guard let move = moves.first else {
            orbiting = false
            isBusy = false
            report = FramePacingReport(intervals: recording ?? [])
            recording = nil
            let facesMatch = model.facelets() == CubeModel.superflipFacelets
            status = (report?.summary ?? "no frames recorded") + (facesMatch ? "" : "\nSTATE MISMATCH")
            log.info("[RendererSpike] playback: \(self.status, privacy: .public)")
            return
        }
        animate(move) { [weak self] in self?.play(moves.dropFirst()) }
    }

    private func animate(_ move: CubeModel.Move, then done: @escaping @MainActor () -> Void) {
        let (pivot, target) = model.beginTurn(move)
        guard let view else {
            pivot.transform = target
            model.endTurn()
            done()
            return
        }
        let duration = move.quarterTurns == 2 ? Self.halfTurn : Self.quarterTurn
        completion = view.scene.subscribe(to: AnimationEvents.PlaybackCompleted.self, on: pivot) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.completion = nil
                self?.model.endTurn()
                done()
            }
        }
        pivot.move(to: target, relativeTo: pivot.parent, duration: duration, timingFunction: .easeInOut)
    }
}

extension CubeModel {
    /// Expected state after the script, from spec/fixtures/moves.txt.
    static let superflipFacelets = "UBULURUFURURFRBRDRFUFLFRFDFDFDLDRDBDLULBLFLDLBUBRBLBDB"
}
