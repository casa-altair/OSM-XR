import UIKit
import ARKit
import Vision

typealias Joint = VNHumanHandPoseObservation.JointName

struct TrackedHand {
    var joints: [Joint: CGPoint]   // screen coordinates
    var chirality: VNChirality

    func p(_ j: Joint) -> CGPoint? { joints[j] }

    /// Wrist to middle-finger knuckle: a scale reference that is stable while fingers move.
    var size: CGFloat {
        guard let w = p(.wrist) else { return 1 }
        if let m = p(.middleMCP) { return max(dist(w, m), 1) }
        if let i = p(.indexMCP) { return max(dist(w, i), 1) }
        return 1
    }

    func isExtended(_ tip: Joint, _ pip: Joint) -> Bool {
        guard let w = p(.wrist), let t = p(tip), let q = p(pip) else { return false }
        return dist(w, t) > dist(w, q) * 1.12
    }

    func isCurled(_ tip: Joint, _ pip: Joint) -> Bool {
        guard let w = p(.wrist), let t = p(tip), let q = p(pip) else { return false }
        return dist(w, t) < dist(w, q) * 1.02
    }

    var pinchRatio: CGFloat {
        guard let t = p(.thumbTip), let i = p(.indexTip) else { return 9 }
        return dist(t, i) / size
    }

    var isPointing: Bool {
        isExtended(.indexTip, .indexPIP) && isCurled(.middleTip, .middlePIP) && isCurled(.ringTip, .ringPIP) && pinchRatio > 0.42
    }

    var isOpenPalm: Bool {
        pinchRatio > 0.6 && isExtended(.indexTip, .indexPIP) && isExtended(.middleTip, .middlePIP)
            && isExtended(.ringTip, .ringPIP) && isExtended(.littleTip, .littlePIP)
    }

    var isFist: Bool {
        isCurled(.indexTip, .indexPIP) && isCurled(.middleTip, .middlePIP) && isCurled(.ringTip, .ringPIP) && isCurled(.littleTip, .littlePIP)
    }

    var pinchPoint: CGPoint? {
        guard let t = p(.thumbTip), let i = p(.indexTip) else { return nil }
        return CGPoint(x: (t.x + i.x) / 2, y: (t.y + i.y) / 2)
    }
}

func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

/// Runs Vision hand-pose detection on ARKit camera frames, one frame at a time, off the main thread.
final class HandTracker {
    private let queue = DispatchQueue(label: "omnixr.hands", qos: .userInteractive)
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    private var busy = false

    /// Call on the main thread. Frames arriving while the previous one is still processing are skipped.
    func process(_ frame: ARFrame, viewSize: CGSize, orientation: UIInterfaceOrientation,
                 completion: @escaping ([TrackedHand]) -> Void) {
        guard !busy, viewSize.width > 0 else { return }
        busy = true
        let pixels = frame.capturedImage
        let display = frame.displayTransform(for: orientation, viewportSize: viewSize)
        let imageOrientation = Self.imageOrientation(for: orientation)
        queue.async { [request] in
            var hands: [TrackedHand] = []
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: imageOrientation)
            if (try? handler.perform([request])) != nil {
                for obs in request.results ?? [] {
                    guard let pts = try? obs.recognizedPoints(.all) else { continue }
                    var joints: [Joint: CGPoint] = [:]
                    // Thumb and index tips are often half-hidden during a pinch, so accept weaker guesses for them.
                    for (name, rp) in pts where rp.confidence > (name == .thumbTip || name == .indexTip ? 0.1 : 0.3) {
                        joints[name] = Self.toScreen(rp.location, orientation: imageOrientation, display: display, size: viewSize)
                    }
                    if joints.count >= 12 { hands.append(TrackedHand(joints: joints, chirality: obs.chirality)) }
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                completion(hands)
            }
        }
    }

    /// The camera sensor is landscape (upright when the interface is landscapeRight).
    private static func imageOrientation(for o: UIInterfaceOrientation) -> CGImagePropertyOrientation {
        switch o {
        case .landscapeRight: return .up
        case .landscapeLeft: return .down
        case .portraitUpsideDown: return .left
        default: return .right
        }
    }

    /// Vision gives normalized points in the upright image (origin bottom-left).
    /// Undo the rotation to get raw sensor-image coordinates, then let ARKit map those onto the view.
    private static func toScreen(_ p: CGPoint, orientation: CGImagePropertyOrientation, display: CGAffineTransform, size: CGSize) -> CGPoint {
        let ox = p.x, oy = 1 - p.y
        let raw: CGPoint
        switch orientation {
        case .up: raw = CGPoint(x: ox, y: oy)
        case .down: raw = CGPoint(x: 1 - ox, y: 1 - oy)
        case .left: raw = CGPoint(x: 1 - oy, y: ox)
        default: raw = CGPoint(x: oy, y: 1 - ox)
        }
        let v = raw.applying(display)
        return CGPoint(x: v.x * size.width, y: v.y * size.height)
    }
}
