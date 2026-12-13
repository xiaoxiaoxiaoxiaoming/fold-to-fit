import RealityKit
import UIKit
import simd

/// Local +Y is up. Dimensions are millimetres until converted at the mesh boundary.
@MainActor
enum PillArt {
    private typealias V = SIMD3<Float>

    static func make(_ kind: PillKind, index: Int) -> ModelEntity {
        var surface = Surface()
        let shapes: [ShapeResource]
        let palette: [Int]
        switch kind {
        case .capsule:
            palette = [0xCA593D, 0xF5DFB8, 0xA94733]
            shapes = [capsule(&surface)]
        case .disc:
            palette = [0xEBD5AB, 0xC7A678, 0xFFE9C4]
            shapes = tablet(&surface, outline: roundedPolygon(16, radius: 45),
                            star: false, score: true, index: index)
        case .star:
            palette = [0xE9A635, 0xCC8526, 0xFAC255]
            let points = (0..<10).map { i in
                radial(i, count: 10, radius: i.isMultiple(of: 2) ? 45 : 27)
            }
            shapes = tablet(&surface, outline: points, star: true, score: false, index: index)
        case .triangle:
            palette = [0x568EA0, 0x3E7587, 0x74ACB4]
            shapes = tablet(&surface, outline: roundedPolygon(3, radius: 45, rounding: 12),
                            star: false, score: false, index: index)
        case .oblong:
            palette = [0x9FAC61, 0x798E46, 0xBAC67D]
            let points = roundedPolygon(16, radius: 45).map { V($0.x, 0, $0.z * 0.71) }
            shapes = tablet(&surface, outline: points, star: false, score: true, index: index)
        }

        let materials = palette.map { rgb in
            SimpleMaterial(color: UIColor(red: CGFloat(rgb >> 16) / 255,
                                          green: CGFloat((rgb >> 8) & 255) / 255,
                                          blue: CGFloat(rgb & 255) / 255, alpha: 1),
                           roughness: 0.92, isMetallic: false)
        }
        let entity = ModelEntity(mesh: surface.mesh(), materials: materials)
        entity.components.set(CollisionComponent(shapes: shapes))
        return entity
    }

    // Counterclockwise seen from +Y. The first point faces the top of the board.
    private static func radial(_ i: Int, count: Int, radius: Float) -> V {
        let angle = 2 * Float.pi * Float(i) / Float(count)
        return V(-sin(angle), 0, -cos(angle)) * radius
    }

    private static func roundedPolygon(_ count: Int, radius: Float, rounding: Float = 0) -> [V] {
        var points: [V] = []
        for i in 0..<count {
            let center = radial(i, count: count, radius: radius - rounding)
            if rounding == 0 { points.append(center); continue }
            for j in -2...2 {
                points.append(center + radial(i * 4 + j, count: count * 4, radius: rounding))
            }
        }
        return points
    }

    private static func tablet(_ s: inout Surface, outline: [V], star: Bool,
                               score: Bool, index: Int) -> [ShapeResource] {
        let profile: [(Float, Float)] = [(-18, 0.89), (-14, 1), (14, 1), (18, 0.89)]
        let rings = profile.map { y, scale in outline.map { $0 * scale + V(0, y, 0) } }
        let n = outline.count
        for i in outline.indices {
            let j = (i + 1) % n
            s.triangle(V(0, 18, 0), rings[3][i], rings[3][j], 0)
            s.triangle(V(0, -18, 0), rings[0][j], rings[0][i], 0)
            for k in 0..<3 {
                let tint: UInt32 = k == 0 ? 1 : (k == 2 && (i + index) % 4 == 0 ? 2 : 0)
                s.quad(rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i], tint)
            }
        }

        // A few stepped flecks in the top coat. They have no collision geometry.
        let x: Float = index.isMultiple(of: 2) ? -13 : 8
        s.patch(x, -10, width: 6, depth: 3, tint: 2)
        s.patch(x + 3, -7, width: 6, depth: 3, tint: 2)
        s.patch(-x, 9, width: 3, depth: 3, tint: 1)
        if score {
            s.patch(-1.5, -25, width: 3, depth: 50, tint: 1)
        }
        if star {
            // Five convex kites tile the star; a single hull would fill its notches.
            return stride(from: 0, to: n, by: 2).map { tip in
                let ids = [(tip + n - 1) % n, tip, (tip + 1) % n]
                var points: [V] = [V(0, -18, 0), V(0, 18, 0)]
                for ring in rings {
                    for i in ids { points.append(ring[i]) }
                }
                return hull(points)
            }
        }
        return [hull(rings.flatMap { $0 })]
    }

    private static func capsule(_ s: inout Surface) -> ShapeResource {
        // Axial rings keep the centre colour seam crisp as the capsule rolls.
        let profile: [(Float, Float)] = [
            (-45, 0), (-42.59, 9), (-36, 15.59), (-27, 18),
            (-1, 18), (0, 17.6), (0, 18), (27, 18), (36, 15.59), (42.59, 9), (45, 0)
        ]
        let rings: [[V]] = profile.map { x, radius in
            (0..<12).map { i in
                let a = Float(i) * Float.pi / 6
                return V(x, radius * cos(a), radius * sin(a))
            }
        }
        for k in 0..<(rings.count - 1) {
            let tint: UInt32 = k < 4 ? 0 : (k < 6 ? 2 : 1)
            for i in 0..<12 {
                let j = (i + 1) % 12
                if k != 0 { s.triangle(rings[k][i], rings[k][j], rings[k + 1][j], tint) }
                if k != rings.count - 2 { s.triangle(rings[k][i], rings[k + 1][j], rings[k + 1][i], tint) }
            }
        }
        let points = [V(-45, 0, 0), V(45, 0, 0)] + [1, 2, 3, 7, 8, 9].flatMap { rings[$0] }
        return hull(points)
    }

    private static func hull(_ points: [V]) -> ShapeResource {
        ShapeResource.generateConvex(from: points.map { $0 * 0.001 })
    }

    private struct Surface {
        private var vertices: [V] = []
        private var normals: [V] = []
        private var faces: [UInt32] = []

        mutating func triangle(_ a: V, _ b: V, _ c: V, _ tint: UInt32) {
            let normal = simd_normalize(simd_cross(b - a, c - a))
            vertices += [a * 0.001, b * 0.001, c * 0.001]
            normals += [normal, normal, normal]
            faces.append(tint)
        }

        mutating func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ tint: UInt32) {
            triangle(a, b, c, tint)
            triangle(a, c, d, tint)
        }

        mutating func patch(_ x: Float, _ z: Float, width w: Float, depth d: Float, tint: UInt32) {
            let y: Float = 18.08
            quad(V(x, y, z), V(x, y, z + d), V(x + w, y, z + d), V(x + w, y, z), tint)
        }

        @MainActor func mesh() -> MeshResource {
            var descriptor = MeshDescriptor(name: "Pill")
            descriptor.positions = .init(vertices)
            descriptor.normals = .init(normals)
            descriptor.primitives = .triangles(vertices.indices.map { UInt32($0) })
            descriptor.materials = .perFace(faces)
            do {
                return try MeshResource.generate(from: [descriptor])
            } catch {
                assertionFailure("Invalid pill geometry: \(error)")
                return MeshResource.generateBox(size: [0.045, 0.036, 0.045])
            }
        }
    }
}
