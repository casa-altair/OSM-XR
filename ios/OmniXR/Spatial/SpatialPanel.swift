import UIKit
import simd

/// A flat UIKit screen that lives at a fixed pose in the AR world.
/// Local axes: +x right, +y up, +z towards the viewer at placement time.
final class SpatialPanel {
    let chrome: PanelChromeView
    var transform = matrix_identity_float4x4
    var widthMeters: Float
    let defaultDistance: Float
    var placed = false

    var isOpen: Bool {
        get { !chrome.isHidden }
        set { chrome.isHidden = !newValue }
    }

    var position: SIMD3<Float> { transform.columns.3.xyz }
    var heightMeters: Float { widthMeters * Float(chrome.bounds.height / max(chrome.bounds.width, 1)) }

    init(chrome: PanelChromeView, widthMeters: Float, distance: Float) {
        self.chrome = chrome
        self.widthMeters = widthMeters
        self.defaultDistance = distance
        chrome.layer.anchorPoint = .zero
        chrome.layer.position = .zero
        chrome.isHidden = true
    }

    /// Places the panel upright in the world, facing the viewer (AR: only turns left/right).
    func setPose(position: SIMD3<Float>, facing viewer: SIMD3<Float>) {
        let to = viewer - position
        let yaw = atan2(to.x, to.z)
        var m = simd_float4x4(simd_quatf(angle: yaw, axis: [0, 1, 0]))
        m.columns.3 = SIMD4(position, 1)
        transform = m
        placed = true
    }

    /// Panel sits perpendicular to your gaze — for VR when you are lying down or looking up.
    /// `headUp` is usually the camera's up vector so the panel is not rolled.
    func setPoseFacingViewer(at position: SIMD3<Float>, viewer: SIMD3<Float>, headUp: SIMD3<Float>) {
        var z = viewer - position
        let len = simd_length(z)
        guard len > 1e-4 else { return }
        z /= len
        var upHint = headUp
        if simd_length(upHint) < 1e-4 { upHint = [0, 1, 0] } else { upHint = simd_normalize(upHint) }
        if abs(simd_dot(z, upHint)) > 0.95 {
            upHint = abs(z.y) > 0.9 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(0, 1, 0)
        }
        let x = simd_normalize(simd_cross(upHint, z))
        let y = simd_cross(z, x)
        var m = simd_float4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(position, 1))
        transform = m
        placed = true
    }

    /// World-space corners: top-left, top-right, bottom-right, bottom-left.
    func corners() -> [SIMD3<Float>] {
        let w = widthMeters / 2, h = heightMeters / 2
        return [SIMD4<Float>(-w, h, 0, 1), SIMD4(w, h, 0, 1), SIMD4(w, -h, 0, 1), SIMD4(-w, -h, 0, 1)]
            .map { (transform * $0).xyz }
    }

    func resize(by k: Float) {
        widthMeters = min(max(widthMeters * k, 0.15), 4)
    }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
