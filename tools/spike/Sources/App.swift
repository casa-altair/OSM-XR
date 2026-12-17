import UIKit
import RealityKit
import ARKit
import SwiftUI

@main
struct SpikeApp: App {
    var body: some SwiftUI.Scene { WindowGroup { Host().ignoresSafeArea() } }
}

struct Host: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> VC { VC() }
    func updateUIViewController(_ vc: VC, context: Context) {}
}

/// Finds out when ARView.renderCallbacks.postProcess can be set without trapping.
/// Launch arguments: "ar" or "nonar", then "load", "appear" or "late".
final class VC: UIViewController {
    let args = ProcessInfo.processInfo.arguments
    lazy var arView = ARView(frame: .zero, cameraMode: args.contains("ar") ? .ar : .nonAR,
                             automaticallyConfigureSession: !args.contains("manual"))
    static var logged = false

    override func viewDidLoad() {
        super.viewDidLoad()
        arView.frame = view.bounds
        arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(arView)
        let anchor = AnchorEntity(world: .zero)
        let box = ModelEntity(mesh: .generateBox(size: 0.3), materials: [SimpleMaterial(color: .red, isMetallic: false)])
        box.position = [0, 0, -1]
        anchor.addChild(box)
        if !args.contains("ar") { anchor.addChild(PerspectiveCamera()) }
        arView.scene.addAnchor(anchor)
        NSLog("[spike] args \(args)")
        if args.contains("load") { install("load") }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if args.contains("ar"), args.contains("manual") { arView.session.run(ARWorldTrackingConfiguration()) }
        if args.contains("appear") { install("appear") }
        if args.contains("late") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.install("late") } }
    }

    func install(_ when: String) {
        NSLog("[spike] installing at \(when)")
        arView.renderCallbacks.postProcess = { ctx in
            if !VC.logged {
                VC.logged = true
                NSLog("[spike] frame \(ctx.sourceColorTexture.width)x\(ctx.sourceColorTexture.height) fmt \(ctx.sourceColorTexture.pixelFormat.rawValue) target fmt \(ctx.targetColorTexture.pixelFormat.rawValue)")
            }
            let b = ctx.commandBuffer.makeBlitCommandEncoder()!
            b.copy(from: ctx.sourceColorTexture, to: ctx.targetColorTexture)
            b.endEncoding()
        }
        NSLog("[spike] installed OK at \(when)")
    }
}
