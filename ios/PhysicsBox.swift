import SwiftUI
import UIKit
import RealityKit
import CoreMotion
import Combine
import simd

@MainActor
struct PhysicsBox: UIViewRepresentable {
    let count: Int
    let hinge: HingeState
    let openness: Float
    let active: Bool
    let onReport: (Int, Int, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        context.coordinator.install(in: view, count: count)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.configure(self)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject {
        private typealias V = SIMD3<Float>
        private weak var view: ARView?
        private let root = AnchorEntity(world: SIMD3<Float>.zero)
        private let camera = PerspectiveCamera()
        private let motion = CMMotionManager()
        private var frames: (any Cancellable)?
        private var pills = [ModelEntity]()
        private let mass: Float = 0.035
        private var active = false
        private var configured = false
        private var hinge = HingeState.waiting
        private var openness: Float = 1
        private var picked: ModelEntity?
        private var target = V.zero
        private var elapsed: TimeInterval = 0
        private var report: ((Int, Int, Bool) -> Void)?
        private var viewport = CGSize.zero

        func install(in view: ARView, count: Int) {
            self.view = view
            view.environment.background = .color(color(0xEDE3CE))
            view.scene.addAnchor(root)
            camera.camera.fieldOfViewOrientation = .vertical
            camera.camera.fieldOfViewInDegrees = 22
            camera.orientation = simd_quatf(angle: -.pi / 2, axis: V(1, 0, 0))
            camera.position = V(0, 2.5, 0)
            root.addChild(camera)
            let sun = DirectionalLight()
            sun.light.intensity = 1800
            sun.shadow = .init(maximumDistance: 6, depthBias: 1)
            sun.look(at: .zero, from: V(-0.55, 1, -0.45), relativeTo: nil)
            root.addChild(sun)
            buildCase()
            let positions = pourPositions(count)
            for (index, kind) in PillBatch.kinds(count: count).enumerated() {
                let pill = PillArt.make(kind, index: index)
                let shapes = pill.collision?.shapes ?? [ShapeResource.generateBox(size: V(0.07, 0.036, 0.07))]
                pill.collision = CollisionComponent(shapes: shapes)
                let material = PhysicsMaterialResource.generate(friction: 0.24, restitution: 0.15)
                var body = PhysicsBodyComponent(shapes: shapes, mass: mass, material: material, mode: .dynamic)
                body.isAffectedByGravity = false
                body.linearDamping = 1.4
                body.angularDamping = 2.1
                body.isContinuousCollisionDetectionEnabled = true
                pill.physicsBody = body
                pill.physicsMotion = PhysicsMotionComponent()
                pill.position = positions[index]
                pill.orientation = simd_quatf(angle: Float.random(in: 0...6.28), axis: V(0, 1, 0))
                    * simd_quatf(angle: Float.random(in: -0.28...0.28), axis: V(1, 0, 0))
                root.addChild(pill)
                pills.append(pill)
            }
            let drag = UILongPressGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
            drag.minimumPressDuration = 0
            drag.allowableMovement = .greatestFiniteMagnitude
            view.addGestureRecognizer(drag)
            frames = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                self?.step(event.deltaTime)
            }
        }

        // Rejection sample each layer independently, bounded even on a crowded pour.
        private func pourPositions(_ count: Int) -> [V] {
            var positions: [V] = []
            for layer in 0..<3 {
                let needed = (count + 2 - layer) / 3
                let y = 0.048 + Float(layer) * 0.081
                var points: [V] = []
                for _ in 0..<8 {
                    points.removeAll(keepingCapacity: true)
                    for _ in 0..<120 {
                        let p = V(Float.random(in: 0.049...0.251), y, Float.random(in: -0.151...0.151))
                        if points.allSatisfy({ simd_distance(p, $0) > 0.097 }) { points.append(p) }
                        if points.count == needed { break }
                    }
                    if points.count == needed { break }
                }
                if points.count < needed {
                    points = (0..<12).shuffled().prefix(needed).map { i in
                        V(0.05 + Float(i % 3) * 0.1, y, -0.15 + Float(i / 3) * 0.1)
                    }
                }
                positions += points
            }
            return positions
        }

        func configure(_ box: PhysicsBox) {
            hinge = box.hinge
            openness = min(1, max(0, box.openness))
            report = box.onReport
            if hinge != .open || !box.active { picked = nil }
            guard !configured || active != box.active else { return }
            configured = true
            active = box.active
            for pill in pills {
                pill.physicsBody?.mode = active ? .dynamic : .static
                pill.physicsMotion = PhysicsMotionComponent()
            }
            if active && motion.isDeviceMotionAvailable {
                motion.deviceMotionUpdateInterval = 1.0 / 60.0
                motion.startDeviceMotionUpdates()
            } else {
                motion.stopDeviceMotionUpdates()
            }
        }

        func stop() {
            active = false
            report = nil
            frames?.cancel()
            frames = nil
            motion.stopDeviceMotionUpdates()
        }

        private func color(_ rgb: Int) -> UIColor {
            UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }

        private func block(_ size: V, at point: V, paint: Int?, solid: Bool = false, bevel: Float = 0.003) {
            // Keep vertical dimensions, fit both 36 x 48 cm moulds to 30 x 40.
            let scale = V(5.0 / 6, 1, 5.0 / 6)
            let size = size * scale
            let point = point * scale
            let piece = ModelEntity()
            if let rgb = paint {
                let material = SimpleMaterial(color: color(rgb), roughness: 0.93, isMetallic: false)
                piece.model = ModelComponent(mesh: .generateBox(size: size, cornerRadius: bevel), materials: [material])
            }
            if solid {
                let shape = ShapeResource.generateBox(size: size)
                piece.collision = CollisionComponent(shapes: [shape])
                let material = PhysicsMaterialResource.generate(friction: 0.18, restitution: 0.1)
                piece.physicsBody = PhysicsBodyComponent(shapes: [shape], mass: 1, material: material, mode: .static)
            }
            piece.position = point
            root.addChild(piece)
        }

        private func buildCase() {
            let enamel = 0x507E73, edge = 0xB7CFB0, brass = 0xC98B44
            block(V(0.765, 0.032, 0.529), at: V(0, -0.028, 0), paint: 0x315650, bevel: 0.012)
            block(V(0.72, 0.024, 0.48), at: V(0, -0.012, 0), paint: nil, solid: true)
            for sign: Float in [-1, 1] {
                block(V(0.358, 0.014, 0.48), at: V(sign * 0.181, -0.007, 0),
                      paint: sign < 0 ? 0xA5B9A0 : 0xE4D7AD)
                block(V(0.022, 0.071, 0.52), at: V(sign * 0.371, 0.0175, 0), paint: enamel)
                block(V(0.72, 0.071, 0.022), at: V(0, 0.0175, sign * 0.251), paint: enamel)
                block(V(0.014, 0.005, 0.503), at: V(sign * 0.372, 0.053, 0), paint: edge)
                block(V(0.714, 0.005, 0.014), at: V(0, 0.053, sign * 0.252), paint: edge)
                // Taller invisible containment keeps airborne pieces in the case.
                block(V(0.04, 0.32, 0.56), at: V(sign * 0.38, 0.13, 0), paint: nil, solid: true)
                block(V(0.72, 0.32, 0.04), at: V(0, 0.13, sign * 0.26), paint: nil, solid: true)
                block(V(0.061, 0.024, 0.031), at: V(0, 0.055, sign * 0.25), paint: brass)
                for x: Float in [-0.022, 0, 0.022] {
                    block(V(0.011, 0.004, 0.025), at: V(x, 0.067, sign * 0.25), paint: 0x835932, bevel: 0.001)
                }
                // A shallow tray with an open lip on the hinge side.
                block(V(0.203, 0.014, 0.012), at: V(-0.211, 0.005, sign * 0.115), paint: edge, solid: true)
            }
            block(V(0.012, 0.014, 0.241), at: V(-0.310, 0.005, 0), paint: edge, solid: true)
            block(V(0.012, 0.006, 0.225), at: V(-0.111, 0.001, 0), paint: edge, solid: true, bevel: 0.001)
            block(V(0.182, 0.004, 0.217), at: V(-0.210, -0.0018, 0), paint: 0xC7D4B5, bevel: 0.001)
            block(V(0.72, 0.02, 0.48), at: V(0, 0.266, 0), paint: nil, solid: true)
        }

        private func step(_ seconds: TimeInterval) {
            guard let view, view.bounds.width > 0, view.bounds.height > 0 else { return }
            if viewport != view.bounds.size {
                viewport = view.bounds.size
                let aspect = Float(viewport.width / viewport.height)
                let halfHeight = max(0.232, 0.337 / aspect)
                camera.position.y = 0.090 + halfHeight / tan(Float.pi * 11 / 180)
                picked = nil
            }
            guard active else { return }
            let sample = motion.deviceMotion
            let g = sample?.gravity
            let acceleration = sample?.userAcceleration
            // Portrait device X points right, Y points north, Z points out of the display.
            let gx = Float(g?.x ?? 0), gz = -Float(g?.y ?? 0)
            let normal = Float(g?.z ?? -1)
            let shake = V(-Float(acceleration?.x ?? 0), -Float(acceleration?.z ?? 0),
                          Float(acceleration?.y ?? 0))
            let load = shake * (9.81 / max(1, simd_length(shake)))
            let fold = 1 - openness
            let inverted = max(0, normal) * openness
            for pill in pills {
                let p = pill.position
                if !p.x.isFinite || !p.y.isFinite || !p.z.isFinite ||
                    abs(p.x) > 0.312 || abs(p.z) > 0.212 || p.y < -0.01 || p.y > 0.27 {
                    // Last-resort recovery for a lost contact after a long frame.
                    pill.position = V(p.x < 0 ? -0.15 : 0.15, 0.20, Float.random(in: -0.14...0.14))
                    pill.orientation = simd_quatf(angle: 0, axis: V(0, 1, 0))
                    pill.physicsMotion = PhysicsMotionComponent()
                    continue
                }
                var a = V(gx * 7, -5.5 - abs(normal) * 4.31, gz * 7) + load
                if picked === pill {
                    let v = pill.physicsMotion?.linearVelocity ?? .zero
                    let goal = target - p
                    let desired = goal * min(23, 1.65 / max(0.001, simd_length(goal)))
                    a = (desired - v) * 32
                } else {
                    // Flattened cross-section: project the rising lid toward the hinge.
                    // Face down, weight transfers in the reverse direction onto the lid.
                    if fold > 0 && pill.visualBounds(relativeTo: root).min.x < -0.001 {
                        let slope = sin(min(Float.pi / 2, fold * Float.pi))
                        a.x += 9.81 * slope
                        if p.x < -0.06 && p.x > -0.128 && abs(p.z) < 0.106 {
                            a.y += 6 * slope
                        }
                    }
                    if p.x > -0.04 { a.x -= 10 * inverted }
                }
                pill.addForce(a * mass, relativeTo: nil)
            }
            elapsed += seconds
            guard elapsed >= 0.125 else { return }
            elapsed = 0
            var left = 0, high = 0
            var settled = picked == nil
            for pill in pills {
                let bounds = pill.visualBounds(relativeTo: root)
                let velocity = pill.physicsMotion
                let check = PillCheck(minX: bounds.min.x, top: bounds.max.y,
                                      speed: simd_length(velocity?.linearVelocity ?? V.zero),
                                      spin: simd_length(velocity?.angularVelocity ?? V.zero))
                if check.onLid { left += 1 }
                if check.high { high += 1 }
                if !check.settled { settled = false }
            }
            let counts = (left, high, settled)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.report?(counts.0, counts.1, counts.2)
            }
        }

        @objc private func handleDrag(_ gesture: UILongPressGestureRecognizer) {
            guard let view, active, hinge == .open else { picked = nil; return }
            let point = gesture.location(in: view)
            switch gesture.state {
            case .began:
                // Ignore the invisible containment roof and pick the topmost pill.
                let hits = view.entities(at: point)
                picked = pills.filter { candidate in hits.contains { $0 === candidate } }
                    .max { $0.position.y < $1.position.y }
                if picked == nil {
                    // Small pills can be narrower than a fingertip.
                    var nearest: CGFloat = 22
                    for pill in pills {
                        guard let center = view.project(pill.position) else { continue }
                        let d = hypot(center.x - point.x, center.y - point.y)
                        if d < nearest { picked = pill; nearest = d }
                    }
                }
                fallthrough
            case .changed:
                guard picked != nil, let ray = view.ray(through: point), ray.direction.y < -0.001
                else { picked = nil; return }
                let hit = ray.origin + ray.direction * ((0.136 - ray.origin.y) / ray.direction.y)
                target = V(min(0.254, max(-0.254, hit.x)), 0.136, min(0.154, max(-0.154, hit.z)))
            default:
                if let pill = picked { pill.physicsMotion?.linearVelocity = .zero }
                picked = nil
            }
        }
    }
}
