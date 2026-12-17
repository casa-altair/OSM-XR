import UIKit
import Metal
import QuartzCore

/// Shows the world once full-screen, or side by side in glasses mode.
/// The UIKit `stage` (screens, cursor, messages) is copied to the right eye by a replicator layer.
/// The 3D/camera view can't be copied that way on a real device (its Metal layer comes out black),
/// so it is drawn into the right eye by `mirror` every frame instead.
final class StereoView: UIView {
    let stage: UIView
    let scene: UIView
    let mirror = MetalMirrorView()
    private let sceneEye = UIView()
    private let mirrorEye = UIView()
    private let rep = ReplicatorView()
    private let uiEye = PassthroughView()

    var enabled = false { didSet { setNeedsLayout() } }
    /// Distance between the two image centres, in points.
    var eyeDistance: CGFloat = 380 { didSet { setNeedsLayout() } }
    var imageScale: CGFloat = 1 { didSet { setNeedsLayout() } }
    var verticalOffset: CGFloat = 0 { didSet { setNeedsLayout() } }

    /// Approximate points per millimetre of iPhone screens (≈460 ppi at 3x, 326 ppi at 2x).
    static var pointsPerMM: CGFloat { UIScreen.main.scale >= 3 ? 6.0 : 6.4 }

    private let mirrorsScene: Bool

    /// With `mirrorsScene` false the replicator copies `scene` too (fine in the simulator, black on devices).
    init(stage: UIView, scene: UIView, mirrorsScene: Bool) {
        self.stage = stage
        self.scene = scene
        self.mirrorsScene = mirrorsScene
        super.init(frame: .zero)
        backgroundColor = .black
        for v in [sceneEye, mirrorEye, uiEye] { v.clipsToBounds = true }
        addSubview(sceneEye)
        addSubview(mirrorEye)
        mirrorEye.addSubview(mirror)
        addSubview(rep)
        rep.addSubview(uiEye)
        if mirrorsScene { sceneEye.addSubview(scene) } else { uiEye.addSubview(scene) }
        uiEye.addSubview(stage)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        let r = rep.layer as! CAReplicatorLayer
        rep.frame = b
        guard enabled else {
            r.instanceCount = 1
            r.instanceTransform = CATransform3DIdentity
            for v in [sceneEye, uiEye] { v.frame = b }
            scene.frame = b
            stage.frame = b
            mirrorEye.isHidden = true
            return
        }
        let half = b.width / 2
        let sep = min(max(eyeDistance, half * 0.6), half * 1.4)
        let w = min(sep, half)
        let left = CGRect(x: b.midX - sep / 2 - w / 2, y: 0, width: w, height: b.height)
        let sw = w * imageScale, sh = b.height * imageScale
        let inner = CGRect(x: (w - sw) / 2, y: (b.height - sh) / 2 + verticalOffset, width: sw, height: sh)

        r.instanceCount = 2
        r.instanceTransform = CATransform3DMakeTranslation(sep, 0, 0)
        uiEye.frame = left
        stage.frame = inner
        sceneEye.frame = left
        scene.frame = inner
        mirrorEye.isHidden = !mirrorsScene
        mirrorEye.frame = left.offsetBy(dx: sep, dy: 0)
        mirror.frame = inner
    }
}

private final class ReplicatorView: PassthroughView {
    override class var layerClass: AnyClass { CAReplicatorLayer.self }
}

/// A Metal layer that shows a copy of another renderer's frames.
final class MetalMirrorView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private static let formats: Set<MTLPixelFormat> = [.bgra8Unorm, .bgra8Unorm_srgb, .rgba16Float, .bgr10a2Unorm,
                                                        .bgra10_xr, .bgra10_xr_srgb, .bgr10_xr, .bgr10_xr_srgb]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .black
        renderLayer.framebufferOnly = false
        renderLayer.isOpaque = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Hand this to the render thread rather than the view.
    var renderLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// Encodes a copy of `src` into the next drawable and presents it with `cb`.
    private static var logged = false

    static func copy(_ src: MTLTexture, to l: CAMetalLayer, with cb: MTLCommandBuffer) {
        if !logged {
            logged = true
            NSLog("[stereo] mirroring \(src.width)x\(src.height) format \(src.pixelFormat.rawValue) supported \(formats.contains(src.pixelFormat))")
        }
        guard formats.contains(src.pixelFormat) else { return }
        if l.device == nil { l.device = src.device }
        if l.pixelFormat != src.pixelFormat { l.pixelFormat = src.pixelFormat }
        let size = CGSize(width: src.width, height: src.height)
        if l.drawableSize != size { l.drawableSize = size }
        guard let d = l.nextDrawable(), d.texture.width == src.width, d.texture.height == src.height,
              let blit = cb.makeBlitCommandEncoder() else { return }
        blit.copy(from: src, to: d.texture)
        blit.endEncoding()
        cb.present(d)
    }
}

/// Covers the screen in glasses mode. The headset button pokes the screen, which becomes
/// press-and-hold on whatever the centre dot is over. Two fingers (phone out of the headset) exits.
final class TouchCatcherView: UIView {
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    var onTwoFingers: (() -> Void)?
    private var down = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if (event?.allTouches?.count ?? touches.count) >= 2 {
            if down { down = false; onUp?() }
            onTwoFingers?()
            return
        }
        guard !down else { return }
        down = true
        onDown?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(event) }

    private func release(_ event: UIEvent?) {
        let stillTouching = event?.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        guard down, !stillTouching else { return }
        down = false
        onUp?()
    }
}

/// The gaze dot in the middle of the view, with a ring that fills while you look at a menu button.
final class ReticleView: UIView {
    private let dot = CAShapeLayer()
    private let ring = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        dot.fillColor = UIColor.white.cgColor
        dot.strokeColor = UIColor(white: 0, alpha: 0.5).cgColor
        dot.lineWidth = 1.5
        ring.fillColor = nil
        ring.strokeColor = Theme.accent.cgColor
        ring.lineWidth = 3
        ring.lineCap = .round
        layer.addSublayer(dot)
        layer.addSublayer(ring)
    }
    required init?(coder: NSCoder) { fatalError() }

    func render(hot: Bool, pressed: Bool, progress: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let r: CGFloat = pressed ? 3 : hot ? 6 : 4
        dot.path = UIBezierPath(arcCenter: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        dot.fillColor = (hot || pressed ? Theme.accent : UIColor.white).cgColor
        ring.path = progress > 0.02
            ? UIBezierPath(arcCenter: c, radius: 12, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * min(1, progress), clockwise: true).cgPath
            : nil
        CATransaction.commit()
    }
}
