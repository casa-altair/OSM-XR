import UIKit
import RealityKit
import simd

/// The virtual surroundings shown in VR mode. Everything is built from simple shapes and
/// textures drawn in code, so nothing has to be downloaded.
final class VREnvironment {
    /// The floor sits this far below your eyes.
    static let eyeHeight: Float = 1.25

    private let root = AnchorEntity(world: .zero)
    private var builtKey: String?

    /// Shows `world` around the camera pose `cam` (nil hides it). Rebuilds only when the world or photo changed.
    func show(_ world: VRWorld?, photoVersion: Int, in scene: RealityKit.Scene, around cam: simd_float4x4) {
        guard let world else {
            root.removeFromParent()
            return
        }
        let key = "\(world.rawValue)-\(photoVersion)"
        if key != builtKey {
            root.children.removeAll()
            switch world {
            case .space: buildSpace()
            case .cinema: buildCinema()
            case .livingRoom: buildLivingRoom()
            case .photo360: buildPhoto()
            }
            builtKey = key
        }
        if root.scene == nil {
            scene.addAnchor(root)
            place(around: cam)
        }
    }

    /// Puts the floor under the viewer, with the room's front where they are looking.
    func place(around cam: simd_float4x4) {
        let p = cam.columns.3.xyz
        root.position = [p.x, p.y - Self.eyeHeight, p.z]
        root.orientation = simd_quatf(angle: HeadTracker.yaw(of: simd_quatf(cam)), axis: [0, 1, 0])
    }

    // MARK: worlds

    private func buildSpace() {
        addSky(Self.starfield())
        let planet = ModelEntity(mesh: .generateSphere(radius: 4), materials: [lit(texture: Self.bands())])
        planet.position = [-9, 5, -22]
        planet.orientation = simd_quatf(angle: 0.35, axis: [0, 0, 1])
        let moon = ModelEntity(mesh: .generateSphere(radius: 1), materials: [lit(UIColor(white: 0.7, alpha: 1))])
        moon.position = [9, 7, -18]
        let tiny = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [lit(UIColor(red: 0.4, green: 0.6, blue: 1, alpha: 1))])
        tiny.position = [4, -3, -14]
        [planet, moon, tiny].forEach { root.addChild($0) }
        let sun = DirectionalLight()
        sun.light.intensity = 3000
        sun.look(at: [-1, -0.4, -1], from: .zero, relativeTo: nil)
        root.addChild(sun)
    }

    private func buildCinema() {
        let carpet = lit(UIColor(red: 0.22, green: 0.03, blue: 0.05, alpha: 1))
        let wall = lit(UIColor(white: 0.07, alpha: 1))
        let curtain = lit(UIColor(red: 0.32, green: 0.02, blue: 0.05, alpha: 1))
        let seat = lit(UIColor(red: 0.5, green: 0.05, blue: 0.08, alpha: 1))

        let floor = ModelEntity(mesh: .generatePlane(width: 14, depth: 18), materials: [carpet])
        floor.position = [0, 0, -3]
        root.addChild(floor)
        box([14, 0.1, 18], at: [0, 7, -3], wall)            // ceiling
        box([14, 7, 0.1], at: [0, 3.5, -12], wall)          // front
        box([14, 7, 0.1], at: [0, 3.5, 6], wall)            // back
        box([0.1, 7, 18], at: [-7, 3.5, -3], curtain)       // left
        box([0.1, 7, 18], at: [7, 3.5, -3], curtain)        // right

        let screen = ModelEntity(mesh: .generatePlane(width: 12, height: 5.2),
                                 materials: [UnlitMaterial(color: UIColor(red: 0.16, green: 0.18, blue: 0.24, alpha: 1))])
        screen.position = [0, 3.7, -11.9]
        root.addChild(screen)
        let frame = UnlitMaterial(color: UIColor(white: 0.55, alpha: 1))
        box([12.3, 0.08, 0.05], at: [0, 6.34, -11.88], frame)
        box([12.3, 0.08, 0.05], at: [0, 1.06, -11.88], frame)

        func addSeat(x: Float, z: Float) {
            box([0.55, 0.45, 0.5], at: [x, 0.225, z], seat)
            box([0.55, 0.6, 0.1], at: [x, 0.75, z + 0.22], seat)
        }
        for (row, z) in [Float(-2.2), -3.4, -4.6].enumerated() {
            for i in 0..<8 { addSeat(x: (Float(i) - 3.5) * 0.7 + (row % 2 == 0 ? 0 : 0.2), z: z) }
        }
        for x in [Float(-2.1), -1.4, -0.7, 0.7, 1.4, 2.1] { addSeat(x: x, z: 0.2) }

        let strip = UnlitMaterial(color: UIColor(red: 0.3, green: 0.75, blue: 1, alpha: 1))
        box([0.05, 0.02, 17], at: [-6.4, 0.02, -3], strip)
        box([0.05, 0.02, 17], at: [6.4, 0.02, -3], strip)

        for x in [Float(-5), 5] {
            let l = PointLight()
            l.light.intensity = 6000
            l.light.attenuationRadius = 10
            l.light.color = UIColor(red: 1, green: 0.8, blue: 0.6, alpha: 1)
            l.position = [x, 5, -6]
            root.addChild(l)
        }
    }

    private func buildLivingRoom() {
        let walls = lit(UIColor(red: 0.86, green: 0.8, blue: 0.7, alpha: 1))
        let white = lit(UIColor(white: 0.95, alpha: 1))
        let wood = lit(UIColor(red: 0.38, green: 0.24, blue: 0.14, alpha: 1))
        let sofaColor = lit(UIColor(red: 0.25, green: 0.33, blue: 0.45, alpha: 1))

        let floor = ModelEntity(mesh: .generatePlane(width: 7, depth: 7), materials: [lit(texture: Self.planks())])
        floor.position = [0, 0, -1]
        root.addChild(floor)
        box([7, 0.1, 7], at: [0, 2.8, -1], white)                 // ceiling
        box([7, 2.8, 0.1], at: [0, 1.4, -4.5], walls)             // front
        box([7, 2.8, 0.1], at: [0, 1.4, 2.5], walls)              // back
        box([0.1, 2.8, 7], at: [-3.5, 1.4, -1], walls)            // left
        box([0.1, 2.8, 7], at: [3.5, 1.4, -1], walls)             // right

        // Window on the left wall.
        let sky = ModelEntity(mesh: .generatePlane(width: 1.8, height: 1.3), materials: [unlit(texture: Self.windowView())])
        sky.position = [-3.44, 1.55, -1.6]
        sky.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
        root.addChild(sky)
        for dz in [Float(-0.92), 0, 0.92] { box([0.06, 1.4, 0.05], at: [-3.42, 1.55, -1.6 + dz], white) }
        for dy in [Float(-0.67), 0.67] { box([0.06, 0.05, 1.9], at: [-3.42, 1.55 + dy, -1.6], white) }

        let rug = ModelEntity(mesh: .generatePlane(width: 2.4, depth: 1.6), materials: [lit(UIColor(red: 0.3, green: 0.45, blue: 0.45, alpha: 1))])
        rug.position = [0, 0.005, -1.3]
        root.addChild(rug)

        // Sofa on the right, facing the middle of the room.
        box([0.9, 0.42, 2.1], at: [2.75, 0.21, -1.3], sofaColor)
        box([0.2, 0.5, 2.1], at: [3.15, 0.67, -1.3], sofaColor)
        box([0.9, 0.62, 0.18], at: [2.75, 0.31, -2.4], sofaColor)
        box([0.9, 0.62, 0.18], at: [2.75, 0.31, -0.2], sofaColor)

        // Coffee table.
        box([1.0, 0.05, 0.55], at: [0, 0.42, -1.3], wood)
        for (dx, dz) in [(-0.45, -0.22), (0.45, -0.22), (-0.45, 0.22), (0.45, 0.22)] as [(Float, Float)] {
            box([0.04, 0.4, 0.04], at: [dx, 0.2, -1.3 + dz], wood)
        }

        // TV cabinet against the front wall.
        box([1.8, 0.5, 0.4], at: [0, 0.25, -4.25], wood)

        // Floor lamp.
        let pole = ModelEntity(mesh: .generateCylinder(height: 1.5, radius: 0.02), materials: [lit(UIColor(white: 0.2, alpha: 1))])
        pole.position = [-2.7, 0.75, -3.8]
        let shade = ModelEntity(mesh: .generateCylinder(height: 0.3, radius: 0.22),
                                materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.88, blue: 0.65, alpha: 1))])
        shade.position = [-2.7, 1.6, -3.8]
        [pole, shade].forEach { root.addChild($0) }

        // Plant.
        let pot = ModelEntity(mesh: .generateCylinder(height: 0.35, radius: 0.18), materials: [lit(UIColor(red: 0.72, green: 0.38, blue: 0.24, alpha: 1))])
        pot.position = [2.9, 0.175, -3.9]
        root.addChild(pot)
        for (o, r) in [(SIMD3<Float>(0, 0.6, 0), Float(0.28)), ([0.12, 0.85, 0.05], 0.2), ([-0.1, 0.8, -0.06], 0.22)] {
            let leaf = ModelEntity(mesh: .generateSphere(radius: r), materials: [lit(UIColor(red: 0.2, green: 0.5, blue: 0.25, alpha: 1))])
            leaf.position = [2.9, 0, -3.9] + o
            root.addChild(leaf)
        }

        // Pictures on the right wall.
        for (i, c) in [UIColor.systemTeal, .systemOrange].enumerated() {
            let pic = ModelEntity(mesh: .generatePlane(width: 0.7, height: 0.5), materials: [UnlitMaterial(color: c.withAlphaComponent(1))])
            pic.position = [3.44, 1.7, -3.2 + Float(i) * 0.9]
            pic.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
            root.addChild(pic)
        }

        let lamp = PointLight()
        lamp.light.intensity = 3000
        lamp.light.attenuationRadius = 5
        lamp.light.color = UIColor(red: 1, green: 0.85, blue: 0.65, alpha: 1)
        lamp.position = [-2.7, 1.6, -3.6]
        let ceiling = PointLight()
        ceiling.light.intensity = 8000
        ceiling.light.attenuationRadius = 8
        ceiling.position = [0, 2.6, -1]
        [lamp, ceiling].forEach { root.addChild($0) }
    }

    private func buildPhoto() {
        let url = AppSettings.shared.photoURL
        if let img = UIImage(contentsOfFile: url.path), let cg = Self.limited(img, maxWidth: 4096) {
            addSky(cg)
        } else {
            addSky(Self.defaultPanorama())
        }
    }

    // MARK: helpers

    private func addSky(_ image: CGImage) {
        guard let t = try? TextureResource(image: image, options: .init(semantic: .color)) else { return }
        var m = UnlitMaterial()
        m.color = .init(tint: .white, texture: .init(t))
        let sky = ModelEntity(mesh: .generateSphere(radius: 40), materials: [m])
        sky.scale = [-1, 1, 1]   // turn the sphere inside out so it's visible from within
        sky.position = [0, Self.eyeHeight, 0]
        root.addChild(sky)
    }

    @discardableResult
    private func box(_ size: SIMD3<Float>, at p: SIMD3<Float>, _ m: Material) -> ModelEntity {
        let e = ModelEntity(mesh: .generateBox(size: size), materials: [m])
        e.position = p
        root.addChild(e)
        return e
    }

    private func lit(_ c: UIColor) -> SimpleMaterial {
        SimpleMaterial(color: c, roughness: 0.85, isMetallic: false)
    }

    private func lit(texture: CGImage) -> Material {
        guard let t = try? TextureResource(image: texture, options: .init(semantic: .color)) else { return lit(.gray) }
        var m = SimpleMaterial()
        m.color = .init(tint: .white, texture: .init(t))
        m.roughness = 0.85
        m.metallic = 0
        return m
    }

    private func unlit(texture: CGImage) -> Material {
        guard let t = try? TextureResource(image: texture, options: .init(semantic: .color)) else { return UnlitMaterial(color: .cyan) }
        var m = UnlitMaterial()
        m.color = .init(tint: .white, texture: .init(t))
        return m
    }

    // MARK: textures

    private struct Seeded {
        var s: UInt64
        mutating func next() -> CGFloat {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(s >> 33) / CGFloat(1 << 31)
        }
    }

    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { body($0.cgContext) }.cgImage!
    }

    private static func vertical(_ ctx: CGContext, _ colors: [UIColor], _ locs: [CGFloat], _ h: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map(\.cgColor) as CFArray, locations: locs)!
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func glow(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, _ color: UIColor) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                           colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }

    static func starfield() -> CGImage {
        draw(2048, 1024) { ctx in
            vertical(ctx, [UIColor(red: 0.01, green: 0.01, blue: 0.04, alpha: 1), UIColor(red: 0.04, green: 0.02, blue: 0.1, alpha: 1),
                           UIColor(red: 0.01, green: 0.01, blue: 0.04, alpha: 1)], [0, 0.5, 1], 1024)
            var r = Seeded(s: 42)
            let nebula: [UIColor] = [UIColor(red: 0.5, green: 0.15, blue: 0.7, alpha: 0.35), UIColor(red: 0.1, green: 0.5, blue: 0.7, alpha: 0.3),
                                     UIColor(red: 0.8, green: 0.25, blue: 0.4, alpha: 0.25)]
            for i in 0..<7 {
                glow(ctx, CGPoint(x: r.next() * 2048, y: 250 + r.next() * 520), 160 + r.next() * 260, nebula[i % nebula.count])
            }
            for _ in 0..<3000 {
                let p = CGPoint(x: r.next() * 2048, y: r.next() * 1024)
                let s = 0.5 + pow(r.next(), 3) * 2.4
                let tint = r.next()
                ctx.setFillColor(UIColor(red: tint > 0.8 ? 0.8 : 1, green: 0.92, blue: tint < 0.2 ? 0.8 : 1, alpha: 0.35 + r.next() * 0.65).cgColor)
                ctx.fillEllipse(in: CGRect(x: p.x, y: p.y, width: s, height: s))
            }
        }
    }

    static func bands() -> CGImage {
        draw(512, 256) { ctx in
            var r = Seeded(s: 7)
            var y: CGFloat = 0
            while y < 256 {
                let h = 6 + r.next() * 22
                let k = r.next()
                ctx.setFillColor(UIColor(red: 0.75 + k * 0.2, green: 0.5 + k * 0.25, blue: 0.3 + k * 0.15, alpha: 1).cgColor)
                ctx.fill(CGRect(x: 0, y: y, width: 512, height: h))
                y += h
            }
        }
    }

    static func planks() -> CGImage {
        draw(1024, 1024) { ctx in
            var r = Seeded(s: 3)
            let rows = 14
            let h = 1024 / CGFloat(rows)
            for row in 0..<rows {
                var x: CGFloat = -r.next() * 300
                while x < 1024 {
                    let w = 220 + r.next() * 260
                    let k = r.next() * 0.12
                    ctx.setFillColor(UIColor(red: 0.55 + k, green: 0.38 + k * 0.8, blue: 0.22 + k * 0.5, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: x, y: CGFloat(row) * h, width: w - 2, height: h - 2))
                    x += w
                }
            }
        }
    }

    static func windowView() -> CGImage {
        draw(512, 370) { ctx in
            vertical(ctx, [UIColor(red: 0.45, green: 0.7, blue: 0.95, alpha: 1), UIColor(red: 0.85, green: 0.93, blue: 1, alpha: 1)], [0, 1], 370)
            ctx.setFillColor(UIColor(red: 0.35, green: 0.55, blue: 0.4, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 290, width: 512, height: 80))
            ctx.setFillColor(UIColor(red: 0.25, green: 0.45, blue: 0.32, alpha: 1).cgColor)
            for i in 0..<6 { ctx.fillEllipse(in: CGRect(x: CGFloat(i) * 95 - 20, y: 240, width: 120, height: 90)) }
        }
    }

    static func defaultPanorama() -> CGImage {
        draw(2048, 1024) { ctx in
            vertical(ctx, [UIColor(red: 0.12, green: 0.1, blue: 0.3, alpha: 1), UIColor(red: 0.55, green: 0.3, blue: 0.55, alpha: 1),
                           UIColor(red: 1, green: 0.55, blue: 0.3, alpha: 1), UIColor(red: 0.2, green: 0.15, blue: 0.25, alpha: 1)],
                     [0, 0.35, 0.5, 1], 1024)
            glow(ctx, CGPoint(x: 1024, y: 505), 260, UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 0.9))
            var r = Seeded(s: 11)
            for (layer, shade) in [(0, 0.32), (1, 0.2), (2, 0.1)] as [(Int, CGFloat)] {
                ctx.setFillColor(UIColor(red: shade, green: shade * 0.7, blue: shade * 1.2, alpha: 1).cgColor)
                let base = 520 + CGFloat(layer) * 25
                ctx.move(to: CGPoint(x: 0, y: 1024))
                var x: CGFloat = 0
                ctx.addLine(to: CGPoint(x: 0, y: base))
                while x <= 2048 {
                    x += 60 + r.next() * 90
                    ctx.addLine(to: CGPoint(x: x, y: base - r.next() * (110 - CGFloat(layer) * 30)))
                }
                ctx.addLine(to: CGPoint(x: 2048, y: 1024))
                ctx.fillPath()
            }
        }
    }

    private static func limited(_ img: UIImage, maxWidth: CGFloat) -> CGImage? {
        let w = img.size.width * img.scale
        guard w > maxWidth else { return img.cgImage }
        let k = maxWidth / w
        let size = CGSize(width: maxWidth, height: img.size.height * img.scale * k)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}
