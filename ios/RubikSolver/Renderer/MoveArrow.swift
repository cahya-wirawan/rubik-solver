import RealityKit
import SwiftUI
import UIKit
import simd

/// The arrow on the turning layer (TDD §3.3), as geometry in cube grid space. Pure, so tests
/// can pin its direction to the move's rotation, which the oracle fixtures pin to the cube.
enum MoveArrow {
    struct Path: Equatable {
        /// Points along the arc, tail first; the head sits at the last one.
        let points: [SIMD3<Float>]
        let normal: SIMD3<Float>
    }

    /// The arc for `move`, seen from `camera` (a direction in cube grid space). A face that
    /// faces the camera gets a curved arrow drawn on it; a face turned away (L, D, B in the
    /// default view) gets an arc around its layer, outside the cube on the camera's side.
    static func path(for move: CubeModel.Move, camera: SIMD3<Float>) -> Path {
        let n = move.face.normal
        let visible = simd_dot(n, simd_normalize(camera)) > 0.05
        // An orthonormal basis (a, b) of the face plane with a × b = n.
        let a = move.face.right
        let b = simd_cross(n, a)
        // Clockwise seen from outside is a negative angle about the outward normal.
        let sign: Float = move.quarterTurns == 3 ? 1 : -1
        let span: Float = move.quarterTurns == 2 ? .pi * 1.25 : .pi * 0.75
        let centre: SIMD3<Float>
        let radius: Float
        let middle: Float
        if visible {
            centre = n * 1.56
            radius = 0.95
            middle = atan2(0.6, -0.6)  // over the top-left of the face, clear of its centre
        } else {
            centre = n
            radius = 2.25
            let c = camera - simd_dot(camera, n) * n  // the camera's side of the layer
            middle = atan2(simd_dot(c, b), simd_dot(c, a))
        }
        let steps = 28
        let points = (0...steps).map { i -> SIMD3<Float> in
            let t = Float(i) / Float(steps) - 0.5
            let angle = middle + sign * span * t
            return centre + radius * (cos(angle) * a + sin(angle) * b)
        }
        return Path(points: points, normal: n)
    }

    /// Entities for the path: a chain of thin bars and a cone for the head, in the accent
    /// colour, unlit so the arrow reads the same in both themes and from every angle.
    @MainActor
    static func entity(for path: Path) -> Entity {
        let root = Entity()
        let material = UnlitMaterial(color: UIColor(Tokens.Colors.accent))
        let thickness: Float = 0.16
        for (p, q) in zip(path.points, path.points.dropFirst().dropLast(2)) {
            let length = simd_distance(p, q) * 1.8
            let bar = ModelEntity(mesh: .generateBox(size: [thickness, length, thickness], cornerRadius: thickness / 2),
                                  materials: [material])
            bar.position = (p + q) / 2
            bar.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(q - p))
            root.addChild(bar)
        }
        let count = path.points.count
        let base = path.points[count - 3], tip = path.points[count - 1]
        let head = ModelEntity(mesh: .generateCone(height: simd_distance(base, tip) * 1.6, radius: 0.24),
                               materials: [material])
        head.position = (base + tip) / 2
        head.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(tip - base))
        root.addChild(head)
        return root
    }
}
