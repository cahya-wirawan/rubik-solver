import RealityKit
import SwiftUI
import UIKit
import simd

/// The 3D cube built from RealityKit entities (S0-06 spike, production renderer since S2-01).
///
/// The model knows only geometry: 26 cubies on an integer grid (x towards R, y towards U,
/// z towards F, as in the oracle), each with stickers. A turn rotates the cubies of one layer
/// about that face's outward normal. It holds no cube logic: the player paints the state the
/// core computed (`paint`), animates one turn, then paints the next committed state. The
/// renderer is checked against the oracle's golden fixtures by reading sticker colours back
/// from their 3D positions.
@MainActor
final class CubeModel {
    enum Face: Character, CaseIterable {
        case U = "U", R = "R", F = "F", D = "D", L = "L", B = "B"

        var normal: SIMD3<Float> {
            switch self {
            case .U: return [0, 1, 0]
            case .R: return [1, 0, 0]
            case .F: return [0, 0, 1]
            case .D: return [0, -1, 0]
            case .L: return [-1, 0, 0]
            case .B: return [0, 0, -1]
            }
        }

        /// Directions of the face image's top and right edges (TDD §6 table).
        var up: SIMD3<Float> {
            switch self {
            case .U: return [0, 0, -1]
            case .D: return [0, 0, 1]
            default: return [0, 1, 0]
            }
        }

        var right: SIMD3<Float> {
            switch self {
            case .U, .F, .D: return [1, 0, 0]
            case .R: return [0, 0, -1]
            case .L: return [0, 0, 1]
            case .B: return [-1, 0, 0]
            }
        }

        /// Default colour scheme (TDD §6).
        var sticker: Tokens.Sticker {
            switch self {
            case .U: return .white
            case .R: return .red
            case .F: return .green
            case .D: return .yellow
            case .L: return .orange
            case .B: return .blue
            }
        }
    }

    struct Move: Equatable {
        let face: Face
        /// Clockwise quarter-turns seen from outside the face: 1, 2, or 3.
        let quarterTurns: Int

        /// Spike-only parser for the scripted sequences. The real parser is the core's
        /// `parseMoves` (S1-04).
        static func parse(_ text: String) -> [Move] {
            text.split(separator: " ").compactMap { token in
                guard let face = token.first.flatMap(Face.init(rawValue:)) else { return nil }
                switch token.dropFirst() {
                case "": return Move(face: face, quarterTurns: 1)
                case "2": return Move(face: face, quarterTurns: 2)
                case "'": return Move(face: face, quarterTurns: 3)
                default: return nil
                }
            }
        }

        var rotation: simd_quatf {
            simd_quatf(angle: -Float.pi / 2 * Float(quarterTurns), axis: face.normal)
        }
    }

    /// Parent of all cubies; its local space is the cube grid.
    let root = Entity()
    private(set) var cubies: [ModelEntity] = []
    private var pivot: Entity?
    /// The letter each sticker currently shows; a sticker's name is its home face.
    private var letters: [ObjectIdentifier: Character] = [:]
    private var materials: [Character: SimpleMaterial] = [:]

    static let cubieSize: Float = 0.96
    static let stickerSize: Float = 0.82

    init() {
        let body = SimpleMaterial(color: UIColor(Tokens.Colors.cubeBody), roughness: 0.5, isMetallic: false)
        let cubieMesh = MeshResource.generateBox(size: Self.cubieSize, cornerRadius: 0.08)
        let stickerMesh = MeshResource.generateBox(
            size: [Self.stickerSize, Self.stickerSize, 0.02],
            cornerRadius: Self.stickerSize * Float(Tokens.stickerCornerRatio) / 2)
        for face in Face.allCases {
            materials[face.rawValue] = SimpleMaterial(color: UIColor(face.sticker.color), roughness: 0.35, isMetallic: false)
        }
        materials["?"] = SimpleMaterial(color: .gray, roughness: 0.6, isMetallic: false)

        for x in -1...1 {
            for y in -1...1 {
                for z in -1...1 where (x, y, z) != (0, 0, 0) {
                    let position = SIMD3<Float>(Float(x), Float(y), Float(z))
                    let cubie = ModelEntity(mesh: cubieMesh, materials: [body])
                    cubie.position = position
                    for face in Face.allCases where simd_dot(position, face.normal) > 0.5 {
                        let sticker = ModelEntity(mesh: stickerMesh, materials: [materials[face.rawValue]!])
                        sticker.name = String(face.rawValue)
                        sticker.position = face.normal * (Self.cubieSize / 2 + 0.005)
                        // The box's thin axis is local z; turn it to face along the normal.
                        sticker.orientation = simd_quatf(from: [0, 0, 1], to: face.normal)
                        cubie.addChild(sticker)
                        letters[ObjectIdentifier(sticker)] = face.rawValue
                    }
                    root.addChild(cubie)
                    cubies.append(cubie)
                }
            }
        }
    }

    /// Cubies in the layer that `face` turns, by their current grid position.
    func layer(_ face: Face) -> [ModelEntity] {
        cubies.filter { simd_dot($0.position, face.normal) > 0.5 }
    }

    /// Starts a turn: moves the layer under a fresh pivot and returns it with the target
    /// rotation. Call `endTurn()` once the pivot has reached it.
    func beginTurn(_ move: Move) -> (pivot: Entity, target: Transform) {
        precondition(pivot == nil, "a turn is already in progress")
        let pivot = Entity()
        root.addChild(pivot)
        for cubie in layer(move.face) {
            pivot.addChild(cubie, preservingWorldTransform: true)
        }
        self.pivot = pivot
        return (pivot, Transform(scale: .one, rotation: move.rotation, translation: .zero))
    }

    /// Returns the layer to the root and snaps every cubie exactly back onto the grid, so
    /// floating-point error never accumulates across turns.
    func endTurn() {
        guard let pivot else { return }
        for cubie in pivot.children.compactMap({ $0 as? ModelEntity }) {
            root.addChild(cubie, preservingWorldTransform: true)
            cubie.position = cubie.position.rounded()
            cubie.orientation = Self.snapped(cubie.orientation)
        }
        pivot.removeFromParent()
        self.pivot = nil
    }

    /// Applies a move without animation (seek and tests).
    func apply(_ move: Move) {
        let (pivot, target) = beginTurn(move)
        pivot.transform = target
        endTurn()
    }

    func apply(_ moves: [Move]) {
        moves.forEach(apply)
    }

    func reset() {
        endTurn()
        for cubie in cubies {
            cubie.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        }
        // Positions follow from orientation only for a solved cube, so restore them from the
        // stickers' home faces: each cubie's home position is the sum of its sticker normals.
        for cubie in cubies {
            var home = SIMD3<Float>.zero
            for sticker in cubie.children {
                if let face = sticker.name.first.flatMap(Face.init(rawValue:)) { home += face.normal }
            }
            cubie.position = home
        }
    }

    /// The facelet index (URFDLB order) a sticker occupies now, from its 3D position.
    private func faceletIndex(of sticker: Entity, on cubie: Entity) -> Int? {
        let localNormal = simd_normalize(sticker.position)
        let normal = cubie.orientation.act(localNormal).rounded()
        guard let face = Face.allCases.first(where: { $0.normal == normal }),
              let faceIndex = Face.allCases.firstIndex(of: face) else { return nil }
        let p = cubie.position
        let col = Int(simd_dot(p, face.right).rounded()) + 1
        let row = 1 - Int(simd_dot(p, face.up).rounded())
        return faceIndex * 9 + row * 3 + col
    }

    /// Reads the cube back as 54 facelets in URFDLB order from the stickers' 3D positions.
    func facelets() -> String {
        var out = [Character](repeating: "?", count: 54)
        for cubie in cubies {
            for sticker in cubie.children {
                guard let letter = letters[ObjectIdentifier(sticker)],
                      let index = faceletIndex(of: sticker, on: cubie) else { continue }
                out[index] = letter
            }
        }
        for (i, face) in Face.allCases.enumerated() { out[i * 9 + 4] = face.rawValue }
        return String(out)
    }

    /// Shows `facelets` (54 letters, URFDLB order): returns every cubie to its home and
    /// colours each sticker with the letter at its position. Letters outside URFDLB are grey.
    func paint(_ facelets: String) {
        reset()
        let letters = Array(facelets)
        guard letters.count == 54 else { return }
        for cubie in cubies {
            for case let sticker as ModelEntity in cubie.children {
                guard let index = faceletIndex(of: sticker, on: cubie) else { continue }
                let letter = materials[letters[index]] == nil ? "?" : letters[index]
                guard self.letters[ObjectIdentifier(sticker)] != letter else { continue }
                self.letters[ObjectIdentifier(sticker)] = letter
                sticker.model?.materials = [materials[letter]!]
            }
        }
    }

    /// Rounds a rotation to the nearest one that maps grid axes onto grid axes.
    static func snapped(_ q: simd_quatf) -> simd_quatf {
        let m = simd_float3x3(q)
        let r = simd_float3x3(m.columns.0.rounded(), m.columns.1.rounded(), m.columns.2.rounded())
        return simd_quatf(r)
    }
}

private extension SIMD3 where Scalar == Float {
    func rounded() -> SIMD3<Float> { SIMD3(x.rounded(), y.rounded(), z.rounded()) }
}
