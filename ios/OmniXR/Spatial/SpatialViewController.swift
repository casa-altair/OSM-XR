import UIKit
import ARKit
import RealityKit
import WebKit
import Combine
import PhotosUI

final class SpatialViewController: UIViewController, ARSessionDelegate, HandHost, PHPickerViewControllerDelegate {
    private let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    /// Everything you see in the world. In glasses mode it becomes the left eye and is copied to the right.
    private let stage = PassthroughView()
    private lazy var stereo: StereoView = {
        #if targetEnvironment(simulator)
        StereoView(stage: stage, scene: arView, mirrorsScene: false)
        #else
        StereoView(stage: stage, scene: arView, mirrorsScene: true)
        #endif
    }()
    private let panelLayer = PassthroughView()
    private let overlay = HandOverlayView()
    private let stageHUD = PassthroughView()
    private let phoneHUD = PassthroughView()
    private let catcher = TouchCatcherView()
    private let reticle = ReticleView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))
    private let dock = GlassesDock()
    private let launcher = LauncherView()
    private let chip = makeLabel("Starting…", size: 13, weight: .semibold)
    private let toastLabel = makeLabel("", size: 15, weight: .semibold)
    private let recenterBanner = makeLabel("", size: 17, weight: .semibold)
    /// Full-screen tap target while waiting for the user to confirm VR recenter (phone out of headset).
    private let recenterArming = UIView()
    private var pendingRecenter = false
    private let coaching = ARCoachingOverlayView()

    private let settings = AppSettings.shared
    private let head = HeadTracker()
    private let environment = VREnvironment()
    private let tracker = HandTracker()
    private lazy var interaction: HandInteraction = {
        let i = HandInteraction(overlay: overlay); i.host = self; return i
    }()
    private var handsActive = false
    private var glassesOn = false
    private var wantsMirror = false
    /// After a VR recenter, the dock’s “below you” direction follows this orientation (usually your head pose at recenter).
    private var vrWorkspace = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    /// Frames to wait before installing the mirror hook after the renderer changed.
    private var mirrorWait = 10
    private var applied: (vr: Bool, headOnly: Bool, glasses: Bool)?
    private var gazeDwell: (control: UIControl, time: CGFloat)?

    private var panels: [SpatialPanel] = []
    private lazy var youtube = BrowserPanel(
        title: "YouTube", symbol: "play.rectangle.fill", home: URL(string: "https://youtube.com")!,
        quickLinks: [
            ("Home", "https://youtube.com"),
            ("Music", "https://youtube.com/results?search_query=music+mix"),
            ("Lofi", "https://youtube.com/results?search_query=lofi+hip+hop"),
            ("Tech", "https://youtube.com/results?search_query=tech+review"),
            ("Gaming", "https://youtube.com/gaming"),
            ("OSM Blogs", "https://www.youtube.com/@osm-blogs")
        ],
        contentSize: CGSize(width: 1000, height: 760), widthMeters: 1.1, distance: 1.6)
    private lazy var browser = BrowserPanel(
        title: "Browser", symbol: "safari", home: URL(string: "https://www.google.com")!,
        quickLinks: [
            ("Google", "https://www.google.com"),
            ("Wikipedia", "https://en.wikipedia.org"),
            ("Maps", "https://www.openstreetmap.org"),
            ("News", "https://news.google.com"),
            ("Teams", "https://teams.microsoft.com"),
            ("WhatsApp", "https://web.whatsapp.com"),
            ("Hacker News", "https://news.ycombinator.com")
        ],
        contentSize: CGSize(width: 1100, height: 820), widthMeters: 1.05, distance: 1.4,
        defaultDesktop: true)
    private lazy var music = BrowserPanel(
        title: "Spotify", symbol: "music.note", home: URL(string: "https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M")!,
        quickLinks: [
            ("Top Hits", "https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M"),
            ("Top 50 India", "https://open.spotify.com/embed/playlist/37i9dQZEVXbLZ52XmnySJg"),
            ("Top 50 Global", "https://open.spotify.com/embed/playlist/37i9dQZEVXbMDoHDwVN2tF"),
            ("Lofi", "https://open.spotify.com/embed/playlist/37i9dQZF1DWWQRwui0ExPn")
        ],
        contentSize: CGSize(width: 720, height: 560), widthMeters: 0.65, distance: 1.3)
    private lazy var cast: CastPanel = {
        let c = CastPanel(); c.onToast = { [weak self] in self?.toast($0) }; return c
    }()
    private let widget = WidgetPanel()
    private let help = HelpPanel()
    private let settingsPanel = SettingsPanel()
    private lazy var appsPanel = AppsPanel(items: launcherItems().filter { $0.title != "Clear 3D" })

    private var objects: [ModelEntity] = []
    private var heldObjects = Set<ObjectIdentifier>()
    private var nextObject = 0
    private var updateSub: Cancellable?
    private var placedInitial = false
    private var settingsObserver: NSObjectProtocol?

    private var bar = UIStackView()
    private var handsButton: UIButton?
    private var barPortrait: [NSLayoutConstraint] = []
    private var barLandscape: [NSLayoutConstraint] = []
    private var isLandscapeLayout: Bool?
    private var dimTimer: Timer?

    private struct PanelDrag { let panel: SpatialPanel; let distance: Float; let offset: CGPoint; let baseWidth: Float }
    private var drag: PanelDrag?

    var rootView: UIView { stage }
    var launcherVisible: Bool { launcher.isOpen }
    private var stageCenter: CGPoint { CGPoint(x: stage.bounds.midX, y: stage.bounds.midY) }
    private var screenOrientation: UIInterfaceOrientation { view.window?.windowScene?.interfaceOrientation ?? .portrait }

    // MARK: setup

    override func loadView() {
        let v = TouchSensingView()
        v.onTouch = { [weak self] in self?.wakeHUD() }
        view = v
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        stereo.frame = view.bounds
        stereo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stereo)
        for v in [panelLayer, overlay, stageHUD] as [UIView] {
            v.frame = stage.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            stage.addSubview(v)
        }
        for v in [phoneHUD, catcher] as [UIView] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(v)
        }
        arView.session.delegate = self
        arView.renderOptions.insert(.disableMotionBlur)

        coaching.session = arView.session
        coaching.goal = .tracking
        coaching.activatesAutomatically = true
        coaching.frame = arView.bounds
        coaching.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arView.addSubview(coaching)

        for p in [youtube.panel, browser.panel, music.panel, cast.panel, widget.panel, help.panel, settingsPanel.panel, appsPanel.panel] {
            addPanel(p)
        }
        panelLayer.addSubview(dock.view)
        dock.view.isHidden = true
        dock.onSettings = { [weak self] in self?.openSettings() }
        dock.onApps = { [weak self] in self?.openApps() }
        dock.onRecenter = { [weak self] in self?.recenter() }
        dock.onExit = { [weak self] in self?.settings.glasses = false }

        buildHUD()
        launcher.setItems(launcherItems())
        stageHUD.addSubview(launcher)
        reticle.isHidden = true
        stageHUD.addSubview(reticle)

        recenterBanner.textAlignment = .center
        recenterBanner.numberOfLines = 0
        recenterBanner.backgroundColor = UIColor(red: 0.05, green: 0.45, blue: 0.55, alpha: 0.92)
        recenterBanner.layer.cornerRadius = 16
        recenterBanner.clipsToBounds = true
        recenterBanner.isHidden = true
        recenterBanner.isUserInteractionEnabled = false
        recenterBanner.translatesAutoresizingMaskIntoConstraints = false
        stageHUD.addSubview(recenterBanner)
        NSLayoutConstraint.activate([
            recenterBanner.centerXAnchor.constraint(equalTo: stageHUD.centerXAnchor),
            recenterBanner.topAnchor.constraint(equalTo: stageHUD.safeAreaLayoutGuide.topAnchor, constant: 12),
            recenterBanner.widthAnchor.constraint(lessThanOrEqualTo: stageHUD.widthAnchor, multiplier: 0.92),
        ])

        recenterArming.frame = view.bounds
        recenterArming.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        recenterArming.backgroundColor = .clear
        recenterArming.isHidden = true
        recenterArming.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(recenterArmingTapped(_:))))
        view.addSubview(recenterArming)

        catcher.isHidden = true
        catcher.onDown = { [weak self] in
            guard let self else { return }
            if self.confirmRecenterIfPending() { return }
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            self.interaction.gazeDown(at: self.stageCenter)
        }
        catcher.onUp = { [weak self] in self?.interaction.gazeUp() }
        catcher.onTwoFingers = { [weak self] in self?.settings.glasses = false }

        settingsPanel.onPickPhoto = { [weak self] in self?.pickPhoto() }
        settingsObserver = NotificationCenter.default.addObserver(forName: AppSettings.changed, object: nil, queue: .main) { [weak self] _ in
            self?.applySettings()
        }

        updateSub = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
            self?.tick(Float(e.deltaTime))
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(arTapped(_:)))
        arView.addGestureRecognizer(tap)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applied = nil
        applySettings()
        UIApplication.shared.isIdleTimerDisabled = true
        wakeHUD()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        arView.session.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let landscape = view.bounds.width > view.bounds.height
        guard landscape != isLandscapeLayout else { return }
        isLandscapeLayout = landscape
        bar.axis = landscape ? .vertical : .horizontal
        NSLayoutConstraint.deactivate(barPortrait + barLandscape)
        NSLayoutConstraint.activate(landscape ? barLandscape : barPortrait)
        if launcher.isOpen { launcher.hide() }
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { AppDelegate.orientations }

    private func addPanel(_ p: SpatialPanel) {
        panels.append(p)
        panelLayer.addSubview(p.chrome)
        p.chrome.onClose = { [weak p] in p?.isOpen = false }
        p.chrome.onResize = { [weak p] k in p?.resize(by: k) }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(headerPanned(_:)))
        p.chrome.header.addGestureRecognizer(pan)
    }

    private func buildHUD() {
        let chipBox = UIView()
        chipBox.backgroundColor = UIColor(white: 0, alpha: 0.5)
        chipBox.layer.cornerRadius = 15
        chipBox.addSubview(chip)
        chip.pin(to: chipBox, insets: UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12))
        chipBox.isUserInteractionEnabled = false

        toastLabel.textAlignment = .center
        toastLabel.backgroundColor = UIColor(white: 0, alpha: 0.75)
        toastLabel.layer.cornerRadius = 14
        toastLabel.clipsToBounds = true
        toastLabel.alpha = 0
        toastLabel.isUserInteractionEnabled = false

        let apps = makeButton(symbol: "square.grid.2x2.fill", style: .accent, fontSize: 18) { [weak self] in
            guard let self else { return }
            if self.launcher.isOpen { self.launcher.hide() } else { self.showLauncher(at: self.stageCenter) }
        }
        let hands = makeButton(symbol: "hand.raised.fill", fontSize: 18) { [weak self] in self?.toggleHands() }
        handsButton = hands
        let center = makeButton(symbol: "scope", fontSize: 18) { [weak self] in self?.recenter() }
        let add = makeButton(symbol: "cube.fill", fontSize: 18) { [weak self] in self?.addObject() }
        let gear = makeButton(symbol: "gearshape.fill", fontSize: 18) { [weak self] in self?.openSettings() }
        bar = hstack([hands, center, add, gear, apps], spacing: 10)

        for v in [chipBox, bar] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; phoneHUD.addSubview(v) }
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        stageHUD.addSubview(toastLabel)
        let g = phoneHUD.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            chipBox.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            chipBox.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 14),
            toastLabel.centerXAnchor.constraint(equalTo: stageHUD.centerXAnchor),
            toastLabel.topAnchor.constraint(equalTo: stageHUD.safeAreaLayoutGuide.topAnchor, constant: 48),
            toastLabel.widthAnchor.constraint(lessThanOrEqualTo: stageHUD.widthAnchor, multiplier: 0.88),
        ])
        barPortrait = [
            bar.centerXAnchor.constraint(equalTo: g.centerXAnchor),
            bar.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -10),
        ]
        barLandscape = [
            bar.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            bar.centerYAnchor.constraint(equalTo: g.centerYAnchor),
        ]
    }

    /// The phone buttons fade after a few idle seconds so they don't cover the view; any touch brings them back.
    private func wakeHUD() {
        if phoneHUD.alpha < 1 { UIView.animate(withDuration: 0.2) { self.phoneHUD.alpha = 1 } }
        dimTimer?.invalidate()
        dimTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.6) { self?.phoneHUD.alpha = 0.35 }
        }
    }

    private func launcherItems() -> [LauncherItem] {
        [
            LauncherItem(title: "YouTube", symbol: "play.fill", color: UIColor(red: 1, green: 0.18, blue: 0.18, alpha: 1)) { [weak self] in self?.open(self?.youtube) },
            LauncherItem(title: "Browser", symbol: "safari.fill", color: .systemBlue) { [weak self] in self?.open(self?.browser) },
            LauncherItem(title: "Mac Cast", symbol: "macbook", color: UIColor(red: 0.18, green: 0.36, blue: 0.83, alpha: 1)) { [weak self] in
                guard let self else { return }
                self.cast.activate(); self.open(panel: self.cast.panel)
            },
            LauncherItem(title: "Spotify", symbol: "music.note", color: UIColor(red: 0.11, green: 0.73, blue: 0.33, alpha: 1)) { [weak self] in self?.open(self?.music) },
            LauncherItem(title: "Today", symbol: "sun.max.fill", color: .systemOrange) { [weak self] in
                guard let self else { return }
                self.widget.start(); self.open(panel: self.widget.panel)
            },
            LauncherItem(title: "3D object", symbol: "cube.fill", color: .systemTeal) { [weak self] in self?.addObject() },
            LauncherItem(title: "Netflix", symbol: "tv.fill", color: UIColor(red: 0.9, green: 0.04, blue: 0.08, alpha: 1)) { [weak self] in
                self?.openExternal(app: "nflx://", web: "https://www.netflix.com", name: "Netflix")
            },
            LauncherItem(title: "Prime Video", symbol: "play.tv.fill", color: UIColor(red: 0, green: 0.66, blue: 0.88, alpha: 1)) { [weak self] in
                self?.openExternal(app: "primevideo://", web: "https://www.primevideo.com", name: "Prime Video")
            },
            LauncherItem(title: "Hotstar", symbol: "star.fill", color: UIColor(red: 0.07, green: 0.14, blue: 0.45, alpha: 1)) { [weak self] in
                self?.openExternal(app: "hotstarauth://", web: "https://www.hotstar.com", name: "JioHotstar")
            },
            LauncherItem(title: "Settings", symbol: "gearshape.fill", color: .systemIndigo) { [weak self] in self?.openSettings() },
            LauncherItem(title: "Help", symbol: "hand.raised.fill", color: .systemGray) { [weak self] in
                guard let self else { return }
                self.open(panel: self.help.panel)
            },
            LauncherItem(title: "Clear 3D", symbol: "trash.fill", color: UIColor(white: 0.3, alpha: 1)) { [weak self] in self?.clearObjects() },
        ]
    }

    // MARK: modes

    /// Brings camera, tracking, world, hands and the headset view in line with the saved settings.
    private func applySettings() {
        let s = settings
        let vr = s.mode == .vr
        let headOnly = s.usesHeadOnly
        let glasses = s.glasses
        let prev = applied
        var pose = cameraMatrix()

        if prev?.headOnly != headOnly {
            mirrorWait = 10
            if headOnly {
                arView.session.pause()
                arView.cameraMode = .nonAR
                head.orientation = screenOrientation
                head.start(in: arView.scene, from: pose)
            } else {
                head.stop()
                arView.cameraMode = .ar
            }
        }
        if !headOnly, prev == nil || prev!.headOnly || prev!.vr != vr { runSession(vr: vr) }
        head.fieldOfView = glasses ? 80 : 65
        arView.environment.background = vr ? .color(.black) : .cameraFeed()
        coaching.activatesAutomatically = !headOnly
        if headOnly { coaching.setActive(false, animated: false) }
        if headOnly { pose = head.transform.withRotation(of: pose) }
        environment.show(vr ? s.vrWorld : nil, photoVersion: s.photoVersion, in: arView.scene, around: pose)

        handsActive = s.handsActive
        overlay.isHidden = !handsActive
        if !handsActive { interaction.reset() }
        interaction.preferRightHand = s.rightHand
        handsButton?.configuration?.baseForegroundColor = handsActive ? Theme.ink : UIColor(white: 1, alpha: 0.35)
        handsButton?.isEnabled = !vr

        stereo.eyeDistance = CGFloat(s.eyeDistanceMM) * StereoView.pointsPerMM
        stereo.imageScale = CGFloat(s.imageScale)
        stereo.verticalOffset = CGFloat(s.verticalOffset)
        stereo.enabled = glasses
        if glasses != glassesOn || prev == nil { setMirroring(glasses) }
        glassesOn = glasses
        phoneHUD.isHidden = glasses
        catcher.isHidden = !glasses
        reticle.isHidden = !glasses
        dock.view.isHidden = !glasses
        if glasses != prev?.glasses {
            if !glasses && pendingRecenter { cancelPendingRecenter() }
            lockOrientation(landscape: glasses)
            if glasses {
                dock.reset()
                dock.collapse()
                launcher.hide()
                toast("Glasses on: press the headset button to click the centre dot. Look down for the menu.")
            } else {
                interaction.gazeUp()
                if prev != nil { toast("Glasses off") }
            }
        }
        if !placedInitial, headOnly {
            placedInitial = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.openInitialPanels() }
        }
        settingsPanel.refresh()
        if !vr && pendingRecenter { cancelPendingRecenter() }
        applied = (vr, headOnly, glasses)
        updateChip()
    }

    /// In glasses mode, copy every rendered 3D frame into the right eye as well.
    /// The hook is installed from `tick`, because RealityKit traps if it is set before the view is rendering
    /// (for example right after a camera-mode switch).
    private func setMirroring(_ on: Bool) {
        #if targetEnvironment(simulator)
        // RealityKit has no post-processing in the simulator, which copies the Metal layer by itself anyway.
        return
        #endif
        wantsMirror = on
        if !on, arView.renderCallbacks.postProcess != nil { arView.renderCallbacks.postProcess = nil }
    }

    private func installMirrorIfNeeded() {
        guard wantsMirror else { return }
        if mirrorWait > 0 { mirrorWait -= 1; return }
        guard arView.renderCallbacks.postProcess == nil else { return }
        let layer = stereo.mirror.renderLayer
        arView.renderCallbacks.postProcess = { ctx in
            guard let blit = ctx.commandBuffer.makeBlitCommandEncoder() else { return }
            blit.copy(from: ctx.sourceColorTexture, to: ctx.targetColorTexture)
            blit.endEncoding()
            MetalMirrorView.copy(ctx.sourceColorTexture, to: layer, with: ctx.commandBuffer)
        }
    }

    private func runSession(vr: Bool) {
        let c = ARWorldTrackingConfiguration()
        c.planeDetection = [.horizontal, .vertical]
        c.environmentTexturing = .automatic
        if !vr, ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            c.frameSemantics.insert(.personSegmentationWithDepth)
        }
        arView.session.run(c)
    }

    private func lockOrientation(landscape: Bool) {
        AppDelegate.orientations = landscape ? .landscape : .allButUpsideDown
        guard let scene = view.window?.windowScene else { return }
        setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let target: UIInterfaceOrientationMask = landscape && !scene.interfaceOrientation.isLandscape ? .landscapeRight : AppDelegate.orientations
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
    }

    /// World pose of whichever camera is driving the view.
    private func cameraMatrix() -> simd_float4x4 {
        head.running ? head.transform : arView.cameraTransform.matrix
    }

    // MARK: per-frame

    private func tick(_ dt: Float) {
        installMirrorIfNeeded()
        if head.running {
            head.orientation = screenOrientation
            head.update()
        }
        layoutPanels(dt)
        for o in objects where !heldObjects.contains(ObjectIdentifier(o)) {
            o.orientation = simd_quatf(angle: dt * 0.5, axis: [0, 1, 0]) * o.orientation
        }
        if glassesOn { updateGaze(CGFloat(dt)) }
    }

    /// Projects each open panel's four corners and warps its view onto that quad.
    private func layoutPanels(_ dt: Float) {
        let cam = cameraMatrix()
        let viewM = cam.inverse
        let camPos = cam.columns.3.xyz

        func warp(_ v: UIView, _ corners: [SIMD3<Float>]) -> Bool {
            guard corners.allSatisfy({ (viewM * SIMD4($0, 1)).z < -0.05 }) else { return false }
            var pts: [CGPoint] = []
            for c in corners {
                guard let p = arView.project(c) else { return false }
                pts.append(p)
            }
            guard let t = Homography.transform(size: v.bounds.size, tl: pts[0], tr: pts[1], br: pts[2], bl: pts[3]) else { return false }
            v.layer.transform = t
            return true
        }

        var visible: [(SpatialPanel, Float)] = []
        for p in panels {
            guard p.isOpen, p.placed else { continue }
            if warp(p.chrome, p.corners()) {
                p.chrome.alpha = 1
                visible.append((p, simd_distance(p.position, camPos)))
            } else {
                p.chrome.alpha = 0
            }
        }
        if glassesOn {
            let frame = settings.mode == .vr ? vrWorkspace : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            dock.update(camera: cam, frame: frame, dt: dt)
            dock.view.alpha = warp(dock.view, dock.corners()) ? 1 : 0
        }

        // UIKit hit-tests in subview order, so keep the nearest panel last and the dock above all.
        var order: [UIView] = visible.sorted { $0.1 > $1.1 }.map { $0.0.chrome }
        if glassesOn { order.append(dock.view) }
        let current = panelLayer.subviews.filter { v in order.contains { $0 === v } }
        if current != order { order.forEach { panelLayer.bringSubviewToFront($0) } }
    }

    /// Glasses mode: the centre dot. Holding the headset button drags; looking at a menu button for 2 s presses it.
    private func updateGaze(_ dt: CGFloat) {
        let c = stageCenter
        reticle.center = c
        if interaction.gazeHeld {
            interaction.gazeMove(to: c)
            reticle.render(hot: true, pressed: true, progress: 0)
            return
        }
        let target = handTarget(at: c)
        var hot = true
        if case .none = target { hot = false }
        var progress: CGFloat = 0
        if case .control(let ctl) = target, ctl.isDescendant(of: dock.view) {
            let t = (gazeDwell?.control === ctl ? gazeDwell!.time : 0) + dt
            gazeDwell = (ctl, t)
            progress = HandInteraction.dwellProgress(t)
            if t >= HandInteraction.dwellWait + HandInteraction.dwellFill {
                activate(ctl)
                gazeDwell = (ctl, -.infinity)
            }
        } else {
            gazeDwell = nil
        }
        reticle.render(hot: hot, pressed: false, progress: progress)
    }

    // MARK: ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard handsActive else { return }
        tracker.process(frame, viewSize: arView.bounds.size, orientation: screenOrientation) { [weak self] hands in
            guard let self, self.handsActive else { return }
            self.interaction.update(hands)
        }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        if case .normal = camera.trackingState, !placedInitial {
            placedInitial = true
            openInitialPanels()
        }
        updateChip(camera.trackingState)
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        toast("Camera problem: \(error.localizedDescription)")
    }

    private func updateChip(_ state: ARCamera.TrackingState? = nil) {
        if head.running {
            chip.text = "● VR · head tracking"
            chip.textColor = UIColor(red: 0.24, green: 1, blue: 0.6, alpha: 1)
            return
        }
        let s = state ?? arView.session.currentFrame?.camera.trackingState
        let track: String
        switch s {
        case .normal: track = "Tracking"
        case .limited(.initializing): track = "Starting…"
        case .limited(.excessiveMotion): track = "Move slower"
        case .limited(.insufficientFeatures): track = "Point at more detail"
        case .limited: track = "Tracking limited"
        default: track = "No tracking"
        }
        let mode = settings.mode == .vr ? "VR" : handsActive ? "Hands on" : "Hands off"
        chip.text = "● \(track) · \(mode)"
        chip.textColor = s == .normal ? UIColor(red: 0.24, green: 1, blue: 0.6, alpha: 1) : .systemOrange
    }

    private func openInitialPanels() {
        widget.start()
        open(youtube, yaw: 0, dy: 0.05)
        open(panel: widget.panel, yaw: -0.65, dy: 0.12)
        open(panel: help.panel, yaw: 0.65, dy: 0.05)
        toast(glassesOn ? "Look down for the menu" : settings.mode == .vr ? "Tap the grid button for apps"
              : "Hold your palm open for apps, or tap the grid button")
    }

    // MARK: panels

    private func open(_ b: BrowserPanel?, yaw: Float = 0, dy: Float = 0) {
        guard let b else { return }
        b.ensureLoaded()
        open(panel: b.panel, yaw: yaw, dy: dy)
    }

    private func open(panel p: SpatialPanel, yaw: Float = 0, dy: Float = 0) {
        place(p, yaw: yaw, dy: dy)
        p.isOpen = true
    }

    private func openSettings() {
        settingsPanel.refresh()
        open(panel: settingsPanel.panel, dy: -0.05)
    }

    private func openApps() {
        open(panel: appsPanel.panel, dy: -0.02)
    }

    private func place(_ p: SpatialPanel, yaw: Float = 0, dy: Float = 0) {
        if settings.mode == .vr {
            placeVR(p, lateralAngle: yaw, verticalOffset: dy)
        } else {
            let cam = cameraMatrix()
            let camPos = cam.columns.3.xyz
            var fwd = -cam.columns.2.xyz
            fwd.y = 0
            if simd_length(fwd) < 0.01 { fwd = [0, 0, -1] }
            fwd = simd_quatf(angle: yaw, axis: [0, 1, 0]).act(simd_normalize(fwd))
            p.setPose(position: camPos + fwd * p.defaultDistance + [0, dy, 0], facing: camPos)
        }
    }

    /// Lays out panels on a plane perpendicular to the current gaze (works lying on your back).
    private func placeVR(_ p: SpatialPanel, lateralAngle: Float = 0, verticalOffset: Float = 0) {
        let basis = gazeBasis()
        let d = p.defaultDistance
        let pos = basis.origin + basis.forward * d
            + basis.right * sin(lateralAngle) * d
            + basis.up * verticalOffset
        p.setPoseFacingViewer(at: pos, viewer: basis.origin, headUp: basis.up)
    }

    private struct GazeBasis {
        var origin: SIMD3<Float>
        var forward: SIMD3<Float>
        var right: SIMD3<Float>
        var up: SIMD3<Float>
    }

    private func gazeBasis() -> GazeBasis {
        let cam = cameraMatrix()
        let origin = cam.columns.3.xyz
        var forward = -cam.columns.2.xyz
        var right = cam.columns.0.xyz
        var up = cam.columns.1.xyz
        if simd_length(forward) < 1e-4 { forward = [0, 0, -1] } else { forward = simd_normalize(forward) }
        if simd_length(right) < 1e-4 { right = [1, 0, 0] } else { right = simd_normalize(right) }
        if simd_length(up) < 1e-4 { up = [0, 1, 0] } else { up = simd_normalize(up) }
        return GazeBasis(origin: origin, forward: forward, right: right, up: up)
    }

    private func recenter() {
        if settings.mode == .vr {
            if pendingRecenter {
                cancelPendingRecenter()
                toast("Recenter cancelled")
                return
            }
            beginPendingRecenter()
            return
        }
        applyRecenter()
    }

    private func beginPendingRecenter() {
        pendingRecenter = true
        let msg = glassesOn
            ? "  Look where you want the screens, then press the headset button  "
            : "  Look where you want the screens, then touch anywhere  "
        recenterBanner.text = msg
        recenterBanner.isHidden = false
        recenterArming.isHidden = glassesOn
        if !glassesOn {
            view.bringSubviewToFront(recenterArming)
            view.bringSubviewToFront(phoneHUD)
        }
        dock.collapse()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func cancelPendingRecenter() {
        pendingRecenter = false
        recenterBanner.isHidden = true
        recenterArming.isHidden = true
    }

    @objc private func recenterArmingTapped(_ g: UITapGestureRecognizer) {
        guard g.state == .ended else { return }
        _ = confirmRecenterIfPending()
    }

    @discardableResult
    private func confirmRecenterIfPending() -> Bool {
        guard pendingRecenter else { return false }
        cancelPendingRecenter()
        applyRecenter()
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        return true
    }

    private func applyRecenter() {
        let cam = cameraMatrix()
        let open = panels.filter { $0.isOpen }
        let spread: Float = 0.6
        if settings.mode == .vr {
            let basis = gazeBasis()
            for (i, p) in open.enumerated() {
                let angle = (Float(i) - Float(open.count - 1) / 2) * spread
                placeVR(p, lateralAngle: -angle)
            }
            for (i, o) in objects.enumerated() {
                let angle = (Float(i) - Float(objects.count - 1) / 2) * 0.35
                let d: Float = 0.7
                let pos = basis.origin + basis.forward * d + basis.right * sin(angle) * d
                o.setPosition(pos, relativeTo: nil)
                o.look(at: basis.origin, from: pos, relativeTo: nil)
            }
        } else {
            for (i, p) in open.enumerated() {
                let yaw = (Float(i) - Float(open.count - 1) / 2) * spread
                place(p, yaw: -yaw)
            }
            for (i, o) in objects.enumerated() {
                var fwd = -cam.columns.2.xyz; fwd.y = 0
                if simd_length(fwd) < 0.01 { fwd = [0, 0, -1] }
                fwd = simd_quatf(angle: (Float(i) - Float(objects.count - 1) / 2) * 0.3, axis: [0, 1, 0]).act(simd_normalize(fwd))
                o.setPosition(cam.columns.3.xyz + fwd * 0.7 - [0, 0.15, 0], relativeTo: nil)
            }
        }
        if settings.mode == .vr { vrWorkspace = simd_quatf(cam) }
        dock.reset()
        toast(settings.mode == .vr ? "Aligned to where you are looking" : "Moved everything in front of you")
    }

    func beginPanelDrag(_ panel: SpatialPanel, at p: CGPoint) {
        guard let c = arView.project(panel.position) else { return }
        drag = PanelDrag(panel: panel, distance: simd_distance(panel.position, cameraMatrix().columns.3.xyz),
                         offset: CGPoint(x: c.x - p.x, y: c.y - p.y), baseWidth: panel.widthMeters)
        panel.chrome.isHeld = true
    }

    func updatePanelDrag(to p: CGPoint) {
        guard let d = drag, let ray = arView.ray(through: CGPoint(x: p.x + d.offset.x, y: p.y + d.offset.y)) else { return }
        d.panel.setPose(position: ray.origin + ray.direction * d.distance, facing: cameraMatrix().columns.3.xyz)
    }

    func scalePanelDrag(by k: Float) {
        guard let d = drag else { return }
        d.panel.widthMeters = min(max(d.baseWidth * k, 0.15), 4)
    }

    func endPanelDrag() {
        drag?.panel.chrome.isHeld = false
        drag = nil
    }

    @objc private func headerPanned(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: stage)
        switch g.state {
        case .began:
            if let panel = panels.first(where: { $0.chrome.header === g.view }) { beginPanelDrag(panel, at: p) }
        case .changed: updatePanelDrag(to: p)
        default: endPanelDrag()
        }
    }

    // MARK: hand targets

    func handTarget(at p: CGPoint) -> HandTarget {
        if !phoneHUD.isHidden, let hit = phoneHUD.hitTest(stage.convert(p, to: phoneHUD), with: nil) {
            var v: UIView? = hit
            while let cur = v, cur !== phoneHUD {
                if let c = cur as? UIControl, c.isEnabled { return .control(c) }
                v = cur.superview
            }
        }
        var v: UIView? = stage.hitTest(p, with: nil)
        while let cur = v, cur !== stage {
            if let c = cur as? UIControl, c.isEnabled { return .control(c) }
            if let w = cur as? WKWebView { return .web(w) }
            if let cv = cur as? CastVideoView, cv.controlEnabled, cast.client.isConnected { return .cast(cv) }
            if let chrome = cur as? PanelChromeView, let panel = panels.first(where: { $0.chrome === chrome }) { return .panel(panel) }
            v = cur.superview
        }
        if let e = objectRoot(arView.entity(at: p)) { return .object(e) }
        return .none
    }

    private func objectRoot(_ e: Entity?) -> ModelEntity? {
        var cur = e
        while let c = cur {
            if let m = c as? ModelEntity, objects.contains(where: { $0 === m }) { return m }
            cur = c.parent
        }
        return nil
    }

    func rotateObject(_ e: Entity, by delta: CGPoint) {
        let yaw = simd_quatf(angle: Float(delta.x) * 0.012, axis: [0, 1, 0])
        let pitch = simd_quatf(angle: Float(delta.y) * 0.012, axis: [1, 0, 0])
        e.orientation = yaw * pitch * e.orientation
    }

    func setObjectHeld(_ e: Entity, _ held: Bool) {
        if held { heldObjects.insert(ObjectIdentifier(e)) } else { heldObjects.remove(ObjectIdentifier(e)) }
    }

    // MARK: launcher

    func showLauncher(at p: CGPoint) {
        launcher.show(at: p, in: stage.bounds)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func hideLauncher() { launcher.hide() }

    // MARK: 3D objects

    private func addObject(at screenPoint: CGPoint? = nil) {
        let p = screenPoint ?? stageCenter
        let model = ObjectFactory.make(nextObject)
        nextObject += 1
        let anchor: AnchorEntity
        if !head.running, let hit = arView.raycast(from: p, allowing: .estimatedPlane, alignment: .horizontal).first {
            anchor = AnchorEntity(world: hit.worldTransform)
            let b = model.visualBounds(relativeTo: model)
            model.position.y = b.extents.y / 2 - b.center.y + 0.01
        } else {
            let cam = cameraMatrix()
            let fwd = simd_normalize(-cam.columns.2.xyz)
            anchor = AnchorEntity(world: cam.columns.3.xyz + fwd * 0.7)
        }
        anchor.addChild(model)
        arView.scene.addAnchor(anchor)
        arView.installGestures([.translation, .rotation, .scale], for: model)
        objects.append(model)
        toast("\(model.name) added. Drag, pinch or rotate it with your fingers")
    }

    private func clearObjects() {
        for o in objects { o.parent?.removeFromParent() }
        objects.removeAll()
        heldObjects.removeAll()
    }

    @objc private func arTapped(_ g: UITapGestureRecognizer) {
        if launcher.isOpen { launcher.hide() }
    }

    // MARK: 360° photo

    private func pickPhoto() {
        var cfg = PHPickerConfiguration()
        cfg.filter = .images
        cfg.selectionLimit = 1
        let picker = PHPickerViewController(configuration: cfg)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        toast("Loading photo…")
        provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let img = obj as? UIImage, let data = img.jpegData(compressionQuality: 0.9) else { return }
            try? data.write(to: AppSettings.shared.photoURL, options: .atomic)
            DispatchQueue.main.async {
                guard let self else { return }
                self.settings.vrWorld = .photo360
                self.settings.photoVersion += 1
                self.toast(self.settings.mode == .vr ? "360° photo set" : "360° photo set. Switch Mode to VR to see it")
            }
        }
    }

    // MARK: misc

    private func toggleHands() {
        settings.handsOn.toggle()
        toast(settings.handsOn ? "Hand tracking on" : "Hand tracking off (saves battery)")
    }

    private func openExternal(app: String, web: String, name: String) {
        guard let appURL = URL(string: app), let webURL = URL(string: web) else { return }
        toast("Start a video in \(name), then swipe home and reopen \(Brand.app) — it keeps playing as a floating window")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            UIApplication.shared.open(appURL) { ok in
                if !ok { UIApplication.shared.open(webURL) }
            }
        }
    }

    private var toastWork: DispatchWorkItem?
    func toast(_ text: String) {
        toastLabel.text = "  \(text)  "
        UIView.animate(withDuration: 0.2) { self.toastLabel.alpha = 1 }
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in UIView.animate(withDuration: 0.3) { self?.toastLabel.alpha = 0 } }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: w)
    }
}

/// Root view that reports every real touch, so the faded phone buttons can come back.
private final class TouchSensingView: UIView {
    var onTouch: (() -> Void)?
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches { onTouch?() }
        return super.hitTest(point, with: event)
    }
}

private extension simd_float4x4 {
    /// This matrix's position with `other`'s rotation.
    func withRotation(of other: simd_float4x4) -> simd_float4x4 {
        var m = other
        m.columns.3 = columns.3
        return m
    }
}
