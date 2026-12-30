//
//  BusModel.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SceneKit
import UIKit

/// A small 3D bus, built in code and drawn once per direction it faces. The map
/// only ever moves finished pictures around, so many buses cost next to nothing.
@MainActor
final class BusModel {
    static let side: CGFloat = 44
    /// Degrees between pictures; the last few are made up by turning the picture.
    static let step = 10.0

    private static var models: [UIColor: BusModel] = [:]
    static func of(_ color: UIColor) -> BusModel {
        if let model = models[color] { return model }
        let model = BusModel(color: color)
        models[color] = model
        return model
    }

    /// How far above the horizon we look down from.
    private static let pitch = 40.0 * Double.pi / 180

    private let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    private let bus = SCNNode()
    private var pictures: [Int: UIImage] = [:]

    func picture(heading: Double) -> (image: UIImage, turn: CGFloat) {
        let count = Int(360 / Self.step)
        let nearest = Int((heading / Self.step).rounded())
        let turn = (heading - Double(nearest) * Self.step) * .pi / 180
        let index = ((nearest % count) + count) % count
        if let image = pictures[index] { return (image, turn) }
        let image = draw(heading: Double(index) * Self.step * .pi / 180)
        pictures[index] = image
        return (image, turn)
    }

    private func draw(heading: Double) -> UIImage {
        // Looking down at an angle squashes north–south; turn the bus a touch
        // further so it still lines up with the street on the flat map.
        let yaw = atan2(sin(heading) * sin(Self.pitch), cos(heading))
        bus.eulerAngles.y = Float(-yaw)
        let pixels = Self.side * 3
        let shot = renderer.snapshot(atTime: 0, with: CGSize(width: pixels, height: pixels),
                                     antialiasingMode: .multisampling4X)
        guard let cg = shot.cgImage else { return shot }
        return UIImage(cgImage: cg, scale: 3, orientation: .up)
    }

    private init(color: UIColor) {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(bus)
        Self.build(into: bus, color: color)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 1.6
        camera.position = SCNVector3(0, 0.5 + 10 * sin(Self.pitch), 10 * cos(Self.pitch))
        camera.eulerAngles.x = Float(-Self.pitch)
        scene.rootNode.addChildNode(camera)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 850
        sun.eulerAngles = SCNVector3(-1.0, -0.6, 0)
        scene.rootNode.addChildNode(sun)
        let sky = SCNNode()
        sky.light = SCNLight()
        sky.light?.type = .ambient
        sky.light?.intensity = 520
        scene.rootNode.addChildNode(sky)

        renderer.scene = scene
        renderer.pointOfView = camera
    }

    /// Faces north (−z), sits on y = 0, about 2.7 long.
    private static func build(into bus: SCNNode, color: UIColor) {
        func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ fill: UIColor, radius: CGFloat = 0,
                 at p: SCNVector3) {
            let shape = SCNBox(width: w, height: h, length: l, chamferRadius: radius)
            shape.firstMaterial?.diffuse.contents = fill
            let node = SCNNode(geometry: shape)
            node.position = p
            bus.addChildNode(node)
        }
        let glass = UIColor(red: 0.13, green: 0.17, blue: 0.25, alpha: 1)
        let white = UIColor(white: 0.97, alpha: 1)

        // Soft shadow on the road.
        let shadow = SCNPlane(width: 1.5, height: 3.0)
        shadow.cornerRadius = 0.4
        shadow.firstMaterial?.diffuse.contents = UIColor(white: 0, alpha: 0.3)
        shadow.firstMaterial?.lightingModel = .constant
        let ground = SCNNode(geometry: shadow)
        ground.eulerAngles.x = -.pi / 2
        ground.position.y = 0.01
        bus.addChildNode(ground)

        box(1.08, 0.52, 2.7, color, radius: 0.12, at: SCNVector3(0, 0.44, 0))          // lower body
        box(1.02, 0.40, 2.6, glass, radius: 0.08, at: SCNVector3(0, 0.82, 0))          // window band
        box(1.08, 0.16, 2.7, color, radius: 0.08, at: SCNVector3(0, 1.06, 0))          // roof, white on top
        box(0.90, 0.10, 2.46, white, radius: 0.05, at: SCNVector3(0, 1.11, 0))
        box(0.60, 0.12, 0.70, UIColor(white: 0.84, alpha: 1), radius: 0.05, at: SCNVector3(0, 1.2, 0.55))
        for z: Float in [-0.62, 0, 0.62] {                                              // window pillars
            box(1.06, 0.40, 0.07, color, at: SCNVector3(0, 0.82, z))
        }
        for x: Float in [-0.36, 0.36] {
            box(0.22, 0.12, 0.06, UIColor(red: 1, green: 0.95, blue: 0.7, alpha: 1), at: SCNVector3(x, 0.42, -1.35))
            box(0.20, 0.12, 0.06, UIColor(red: 0.9, green: 0.15, blue: 0.15, alpha: 1), at: SCNVector3(x, 0.42, 1.35))
        }
        for x: Float in [-0.5, 0.5] {
            for z: Float in [-0.82, 0.82] {
                let wheel = SCNCylinder(radius: 0.22, height: 0.14)
                wheel.firstMaterial?.diffuse.contents = UIColor(white: 0.12, alpha: 1)
                let node = SCNNode(geometry: wheel)
                node.eulerAngles.z = .pi / 2
                node.position = SCNVector3(x, 0.22, z)
                bus.addChildNode(node)
            }
        }
    }
}
