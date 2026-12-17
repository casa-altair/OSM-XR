import UIKit
import CoreMotion
import RealityKit
import simd

/// Turns the RealityKit camera with the phone's motion sensors (rotation only), for VR with the camera fully off.
final class HeadTracker {
    let camera = PerspectiveCamera()
    private let anchor = AnchorEntity(world: .zero)
    private let motion = CMMotionManager()
    private var yawOffset: Float = 0
    private var alignTo: Float?
    private(set) var running = false
    var orientation: UIInterfaceOrientation = .portrait

    init() {
        anchor.addChild(camera)
    }

    var fieldOfView: Float {
        get { camera.camera.fieldOfViewInDegrees }
        set { camera.camera.fieldOfViewInDegrees = newValue }
    }

    var transform: simd_float4x4 { camera.transformMatrix(relativeTo: nil) }

    /// Starts at `pose`'s position, facing the same compass direction, so switching from AR feels seamless.
    func start(in scene: RealityKit.Scene, from pose: simd_float4x4) {
        camera.position = pose.columns.3.xyz
        alignTo = Self.yaw(of: simd_quatf(pose))
        if anchor.scene == nil { scene.addAnchor(anchor) }
        if !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 60
            motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
        }
        running = true
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        anchor.removeFromParent()
        running = false
    }

    /// Call every frame.
    func update() {
        guard running, let a = motion.deviceMotion?.attitude.quaternion else { return }
        let device = simd_quatf(ix: Float(a.x), iy: Float(a.y), iz: Float(a.z), r: Float(a.w))
        // Core Motion's world has Z up; RealityKit's has Y up.
        let zUpToYUp = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        var q = zUpToYUp * device * screenRotation
        if let target = alignTo {
            yawOffset = target - Self.yaw(of: q)
            alignTo = nil
        }
        q = simd_quatf(angle: yawOffset, axis: [0, 1, 0]) * q
        camera.orientation = q
    }

    /// The screen's axes relative to the phone's, for the current interface orientation.
    private var screenRotation: simd_quatf {
        switch orientation {
        case .landscapeRight: return simd_quatf(angle: -.pi / 2, axis: [0, 0, 1])
        case .landscapeLeft: return simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        case .portraitUpsideDown: return simd_quatf(angle: .pi, axis: [0, 0, 1])
        default: return simd_quatf(angle: 0, axis: [0, 0, 1])
        }
    }

    static func yaw(of q: simd_quatf) -> Float {
        let f = q.act([0, 0, -1])
        return atan2(-f.x, -f.z)
    }
}
