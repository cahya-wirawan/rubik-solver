import Combine
import Metal
import RealityKit
import RubikCore
import SwiftUI
import UIKit
import simd

/// One animated step the 3D cube shows on its way to a new state.
struct CubeTurn: Equatable {
    let move: CubeModel.Move
    /// The committed state the turn ends in; painted exactly once the animation finishes.
    let target: String
    let duration: TimeInterval
}

/// The 3D cube (TDD §3.3, S2-01): RealityKit in non-AR mode, the three-quarter view showing
/// U, F and R, drag or buttons to orbit, and "Show hidden faces". It draws `facelets`; when
/// `turn` ends in them it animates that turn first. Orbiting changes the viewpoint only.
struct Cube3DView: UIViewRepresentable {
    let facelets: String
    var turn: CubeTurn?
    /// The move to mark with an arrow on its layer (S2-02); hidden while a turn plays.
    var arrow: CubeModel.Move?
    @Binding var showHidden: Bool
    /// Yaw steps requested by the orbit buttons; each change turns the view by 45 degrees.
    var yawSteps: Int = 0
    /// Called once if turns keep missing the frame budget (TDD §3.3 fallback to the net).
    var onSlowFrames: () -> Void = {}

    func makeCoordinator() -> CubeScene { CubeScene() }

    func makeUIView(context: Context) -> ARView {
        let view = context.coordinator.makeView()
        context.coordinator.paint(facelets)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let scene = context.coordinator
        scene.onSlowFrames = onSlowFrames
        scene.setHidden(showHidden)
        scene.setYawSteps(yawSteps)
        scene.show(facelets, turn: turn)
        scene.setArrow(arrow)
    }

    /// False when the device cannot run the renderer, so the app shows the net instead.
    static var isSupported: Bool { MTLCreateSystemDefaultDevice() != nil }
}

/// Owns the RealityKit scene of `Cube3DView`.
@MainActor
final class CubeScene: NSObject {
    let model = CubeModel()
    var onSlowFrames: () -> Void = {}

    private let orbit = Entity()
    private weak var view: ARView?
    private var updates: Cancellable?
    private var completion: Cancellable?
    /// The state painted or being animated towards.
    private var shown: String?
    private var animating: CubeTurn?
    private var hidden = false
    private var yawSteps = 0
    /// Drag offsets on top of the preset view.
    private var dragYaw: Float = 0
    private var dragPitch: Float = 0
    private var recording: [TimeInterval]?
    private var turnSamples: [TimeInterval] = []
    private var reportedSlow = false
    private var arrowMove: CubeModel.Move?
    private var arrowEntity: Entity?

    static let cameraPosition: SIMD3<Float> = [0.75, 0.68, 1.0]
    /// At least this many frames over several turns before judging frame pacing.
    static let pacingSampleFrames = 90

    func makeView() -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        let anchor = AnchorEntity(world: .zero)
        model.root.scale = SIMD3(repeating: 0.135)
        orbit.addChild(model.root)
        anchor.addChild(orbit)

        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 32
        camera.look(at: .zero, from: Self.cameraPosition, relativeTo: nil)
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
            MainActor.assumeIsolated { self?.recording?.append(event.deltaTime) }
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        view.addGestureRecognizer(pan)
        self.view = view
        return view
    }

    func paint(_ facelets: String) {
        model.paint(facelets)
        shown = facelets
    }

    /// Draws `facelets`, animating `turn` first if it ends there. A new state that arrives
    /// mid-turn finishes the turn at once (restoring the committed state) and is drawn as is.
    func show(_ facelets: String, turn: CubeTurn?) {
        if let animating {
            if animating.target == facelets { return }
            finishTurn()
        }
        guard facelets != shown else { return }
        if let turn, turn.target == facelets, let view {
            start(turn, in: view)
        } else {
            paint(facelets)
        }
    }

    private func start(_ turn: CubeTurn, in view: ARView) {
        animating = turn
        drawArrow()
        shown = turn.target
        recording = []
        let (pivot, target) = model.beginTurn(turn.move)
        completion = view.scene.subscribe(to: AnimationEvents.PlaybackCompleted.self, on: pivot) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishTurn() }
        }
        pivot.move(to: target, relativeTo: pivot.parent, duration: turn.duration, timingFunction: .easeInOut)
    }

    private func finishTurn() {
        guard let turn = animating else { return }
        completion = nil
        animating = nil
        model.endTurn()
        model.paint(turn.target)
        shown = turn.target
        if let recording { checkPacing(recording) }
        recording = nil
        drawArrow()
    }

    // MARK: Arrow

    func setArrow(_ move: CubeModel.Move?) {
        guard move != arrowMove else { return }
        arrowMove = move
        drawArrow()
    }

    /// The camera's direction in cube grid space under the current orbit.
    private var cameraInCube: SIMD3<Float> {
        orientation().inverse.act(Self.cameraPosition)
    }

    private func drawArrow() {
        arrowEntity?.removeFromParent()
        arrowEntity = nil
        guard animating == nil, let move = arrowMove else { return }
        let entity = MoveArrow.entity(for: MoveArrow.path(for: move, camera: cameraInCube))
        model.root.addChild(entity)
        arrowEntity = entity
    }

    /// TDD §10.1: at least 95% of frames within budget during turns. Judged over the turns so
    /// far once there are enough frames; a miss is reported once.
    private func checkPacing(_ intervals: [TimeInterval]) {
        turnSamples += intervals.dropFirst()
        guard !reportedSlow, turnSamples.count >= Self.pacingSampleFrames else { return }
        let budget = FramePacingReport.budget(maximumFramesPerSecond: view?.window?.screen.maximumFramesPerSecond)
        if let report = FramePacingReport(intervals: [0] + turnSamples.suffix(Self.pacingSampleFrames * 2), budget: budget),
           !report.meetsTarget {
            reportedSlow = true
            onSlowFrames()
        }
    }

    // MARK: Viewpoint

    func setHidden(_ value: Bool) {
        guard value != hidden else { return }
        hidden = value
        dragYaw = 0
        dragPitch = 0
        applyOrientation(animated: true)
    }

    func setYawSteps(_ steps: Int) {
        guard steps != yawSteps else { return }
        yawSteps = steps
        applyOrientation(animated: true)
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard let view else { return }
        let delta = pan.translation(in: view)
        pan.setTranslation(.zero, in: view)
        dragYaw += Float(delta.x) * 0.01
        dragPitch = max(-1.0, min(1.0, dragPitch + Float(delta.y) * 0.01))
        applyOrientation(animated: false, redrawArrow: pan.state == .ended || pan.state == .cancelled)
    }

    /// The camera's right axis in world space, for pitching the cube towards or away from it.
    private static var cameraRight: SIMD3<Float> {
        simd_normalize(simd_cross(-cameraPosition, [0, 1, 0]))
    }

    /// The orientation that shows the cube as the camera would see it from the opposite corner
    /// with the same up direction: D, L and B in view (TDD §3.3 "Show hidden faces").
    static var hiddenFacesOrientation: simd_quatf {
        func frame(_ eye: SIMD3<Float>) -> simd_float3x3 {
            let back = simd_normalize(eye)
            let right = simd_normalize(simd_cross([0, 1, 0], back))
            return simd_float3x3(right, simd_cross(back, right), back)
        }
        // Rotating the cube by q seen from `eye` looks like the still cube seen from q⁻¹·eye.
        return simd_quatf(frame(cameraPosition) * frame(-cameraPosition).transpose)
    }

    private func orientation() -> simd_quatf {
        let base = hidden ? Self.hiddenFacesOrientation : simd_quatf(angle: 0, axis: [0, 1, 0])
        let yaw = simd_quatf(angle: Float(yawSteps) * .pi / 4 + dragYaw, axis: [0, 1, 0])
        let pitch = simd_quatf(angle: dragPitch, axis: Self.cameraRight)
        return pitch * base * yaw
    }

    private func applyOrientation(animated: Bool, redrawArrow: Bool = true) {
        let target = Transform(scale: .one, rotation: orientation(), translation: .zero)
        if animated, view != nil, !UIAccessibility.isReduceMotionEnabled {
            orbit.move(to: target, relativeTo: orbit.parent, duration: 0.35, timingFunction: .easeInOut)
        } else {
            orbit.transform = target
        }
        if redrawArrow { drawArrow() }  // which side of a layer faces the camera may have changed
    }
}

/// The core's move type; inside `CubeModel` the name `Move` means the renderer's.
typealias CoreMove = Move

extension CubeModel.Move {
    /// The renderer's move for a move the core parsed.
    init?(_ move: CoreMove) {
        guard let face = CubeModel.Face(rawValue: move.face.letter) else { return nil }
        self.init(face: face, quarterTurns: move.quarterTurns)
    }
}
