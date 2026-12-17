import UIKit
import simd

/// Small menu that floats below eye level in glasses mode, below the direction you face until it's opened.
final class GlassesDock {
    let view = PassthroughView(frame: CGRect(x: 0, y: 0, width: 760, height: 140))
    let widthMeters: Float = 0.42
    private(set) var transform = matrix_identity_float4x4
    private var yaw: Float?
    private var items: [UIView] = []
    private let background = UIView()
    private var collapseTimer: Timer?

    var onSettings: (() -> Void)?
    var onApps: (() -> Void)?
    var onRecenter: (() -> Void)?
    var onExit: (() -> Void)?

    init() {
        view.bounds = view.frame
        view.layer.anchorPoint = .zero
        view.layer.position = .zero
        view.layer.allowsEdgeAntialiasing = true

        let menu = makeButton(symbol: "line.3.horizontal", style: .accent, fontSize: 30) { [weak self] in self?.toggle() }
        func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> UIView {
            makeButton(title, symbol: symbol, fontSize: 22) { [weak self] in
                self?.collapse()
                action()
            }
        }
        items = [
            item("Settings", "gearshape.fill") { [weak self] in self?.onSettings?() },
            item("Apps", "square.grid.2x2.fill") { [weak self] in self?.onApps?() },
            item("Recenter", "scope") { [weak self] in self?.onRecenter?() },
            item("Exit", "xmark.circle.fill") { [weak self] in self?.onExit?() },
        ]
        let row = hstack([items[0], items[1], menu, items[2], items[3]], spacing: 12)
        background.backgroundColor = Theme.glass
        background.layer.cornerRadius = 40
        background.layer.borderWidth = 1
        background.layer.borderColor = Theme.line.cgColor
        for v in [background, row] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            background.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: -14),
            background.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: 14),
            background.topAnchor.constraint(equalTo: row.topAnchor, constant: -12),
            background.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: 12),
        ])
        collapse()
    }

    private func toggle() {
        if items[0].isHidden { expand() } else { collapse() }
    }

    private func expand() {
        items.forEach { $0.isHidden = false }
        background.isHidden = false
        collapseTimer?.invalidate()
        collapseTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.collapse() }
    }

    func collapse() {
        items.forEach { $0.isHidden = true }
        background.isHidden = true
        collapseTimer?.invalidate()
    }

    /// Forget the facing direction so the dock appears straight ahead next time.
    func reset() { yaw = nil }

    /// Call every frame with the camera pose. `frame` is what counts as upright (see `SpatialPanel.setPose`).
    func update(camera world: simd_float4x4, frame: simd_quatf, dt: Float) {
        let toWorld = simd_float4x4(frame)
        let cam = toWorld.inverse * world
        let camPos = cam.columns.3.xyz
        let camYaw = HeadTracker.yaw(of: simd_quatf(cam))
        // While closed, follow left/right head turns so the menu is always straight below where you face.
        // While open, hold still so its buttons can be aimed at.
        var y = yaw ?? camYaw
        if items[0].isHidden {
            let d = atan2(sin(camYaw - y), cos(camYaw - y))
            y += d * min(1, dt * 8)
        }
        yaw = y

        let pos = camPos + SIMD3(-sin(y), 0, -cos(y)) * 0.6 + [0, -0.42, 0]
        let z = simd_normalize(camPos - pos)
        let x = simd_normalize(simd_cross([0, 1, 0], z))
        let up = simd_cross(z, x)
        transform = toWorld * simd_float4x4(SIMD4(x, 0), SIMD4(up, 0), SIMD4(z, 0), SIMD4(pos, 1))
    }

    func corners() -> [SIMD3<Float>] {
        let w = widthMeters / 2
        let h = widthMeters * Float(view.bounds.height / view.bounds.width) / 2
        return [SIMD4<Float>(-w, h, 0, 1), SIMD4(w, h, 0, 1), SIMD4(w, -h, 0, 1), SIMD4(-w, -h, 0, 1)].map { (transform * $0).xyz }
    }
}
