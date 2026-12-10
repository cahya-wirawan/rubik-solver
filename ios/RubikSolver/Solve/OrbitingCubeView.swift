import Combine
import RealityKit
import SwiftUI
import UIKit

/// The slowly orbiting cube on the Solve home (TDD §2.2), drawn with the M0 renderer's cube
/// model (RealityKit, non-AR). Decorative: with Reduce Motion it stands still.
struct OrbitingCubeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        OrbitingARView(orbiting: !reduceMotion)
            .accessibilityElement()
            .accessibilityLabel(Text(Strings.cubeOrbitingA11y))
            .accessibilityAddTraits(.isImage)
    }
}

private struct OrbitingARView: UIViewRepresentable {
    let orbiting: Bool

    func makeCoordinator() -> OrbitController { OrbitController() }
    func makeUIView(context: Context) -> ARView { context.coordinator.makeView() }
    func updateUIView(_ view: ARView, context: Context) { context.coordinator.orbiting = orbiting }
}

@MainActor
final class OrbitController {
    /// Radians per second: one turn in about 25 s.
    static let speed: Float = 0.25
    var orbiting = true
    private let model = CubeModel()
    private let orbit = Entity()
    private var updates: Cancellable?

    func makeView() -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        let anchor = AnchorEntity(world: .zero)
        model.root.scale = SIMD3(repeating: 0.1)
        orbit.addChild(model.root)
        orbit.orientation = simd_quatf(angle: -.pi / 9, axis: [0, 1, 0])
        anchor.addChild(orbit)
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 30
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
            MainActor.assumeIsolated {
                guard let self, self.orbiting else { return }
                self.orbit.orientation = simd_quatf(angle: Self.speed * Float(event.deltaTime), axis: [0, 1, 0])
                    * self.orbit.orientation
            }
        }
        return view
    }
}
