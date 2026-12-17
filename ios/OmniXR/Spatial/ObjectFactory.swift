import RealityKit
import UIKit

/// Built-in 3D objects. Each root is a ModelEntity with a collision box so touch and hand gestures can grab it.
enum ObjectFactory {
    static let kinds = ["Planet", "Rocket", "Cube", "Crystal", "OSM-XR logo"]

    static func make(_ index: Int) -> ModelEntity {
        let root = ModelEntity()
        let child: Entity
        switch index % kinds.count {
        case 0: child = planet()
        case 1: child = rocket()
        case 2: child = ModelEntity(mesh: .generateBox(size: 0.16, cornerRadius: 0.025), materials: [mat(.systemPink, metal: true)])
        case 3: child = crystal()
        default: child = logo()
        }
        root.addChild(child)
        let b = root.visualBounds(relativeTo: root)
        root.collision = CollisionComponent(shapes: [ShapeResource.generateBox(size: b.extents).offsetBy(translation: b.center)])
        root.name = kinds[index % kinds.count]
        return root
    }

    private static func mat(_ c: UIColor, metal: Bool = false, rough: Float = 0.3) -> SimpleMaterial {
        SimpleMaterial(color: c, roughness: .float(rough), isMetallic: metal)
    }

    private static func planet() -> Entity {
        let g = Entity()
        g.addChild(ModelEntity(mesh: .generateSphere(radius: 0.08), materials: [mat(UIColor(red: 0.24, green: 0.49, blue: 1, alpha: 1), rough: 0.6)]))
        let ring = ModelEntity(mesh: .generateCylinder(height: 0.003, radius: 0.15), materials: [mat(UIColor(red: 1, green: 0.77, blue: 0.42, alpha: 0.85))])
        ring.scale = [1, 1, 1]
        ring.orientation = simd_quatf(angle: 0.4, axis: [1, 0, 0])
        g.addChild(ring)
        let moon = ModelEntity(mesh: .generateSphere(radius: 0.018), materials: [mat(.lightGray)])
        moon.position = [0.2, 0.03, 0]
        g.addChild(moon)
        return g
    }

    private static func rocket() -> Entity {
        let g = Entity()
        let red = mat(UIColor(red: 1, green: 0.23, blue: 0.31, alpha: 1))
        g.addChild(ModelEntity(mesh: .generateCylinder(height: 0.16, radius: 0.035), materials: [mat(.white, metal: true)]))
        let nose = ModelEntity(mesh: .generateCone(height: 0.08, radius: 0.035), materials: [red])
        nose.position.y = 0.12
        g.addChild(nose)
        let window = ModelEntity(mesh: .generateSphere(radius: 0.014), materials: [mat(Theme.accent, metal: true, rough: 0.1)])
        window.position = [0, 0.035, 0.03]
        g.addChild(window)
        for i in 0..<3 {
            let a = Float(i) * 2 * .pi / 3
            let fin = ModelEntity(mesh: .generateBox(size: [0.005, 0.06, 0.045]), materials: [red])
            fin.position = [sin(a) * 0.045, -0.065, cos(a) * 0.045]
            fin.orientation = simd_quatf(angle: a, axis: [0, 1, 0])
            g.addChild(fin)
        }
        return g
    }

    private static func crystal() -> Entity {
        let g = Entity()
        let m = mat(Theme.accent.withAlphaComponent(0.9), metal: true, rough: 0.1)
        let top = ModelEntity(mesh: .generateCone(height: 0.12, radius: 0.07), materials: [m])
        top.position.y = 0.06
        let bottom = ModelEntity(mesh: .generateCone(height: 0.12, radius: 0.07), materials: [m])
        bottom.position.y = -0.06
        bottom.orientation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        g.addChild(top); g.addChild(bottom)
        return g
    }

    private static func logo() -> Entity {
        let mesh = MeshResource.generateText(Brand.app, extrusionDepth: 0.02, font: .systemFont(ofSize: 0.05, weight: .heavy),
                                             containerFrame: .zero, alignment: .center, lineBreakMode: .byWordWrapping)
        let e = ModelEntity(mesh: mesh, materials: [mat(Theme.accent, metal: true, rough: 0.2)])
        let b = e.visualBounds(relativeTo: nil)
        e.position = -b.center
        return e
    }
}
