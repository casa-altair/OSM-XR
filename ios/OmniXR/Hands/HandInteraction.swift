import UIKit
import WebKit
import RealityKit
import Vision

enum HandTarget {
    case control(UIControl)
    case web(WKWebView)
    case cast(CastVideoView)
    case panel(SpatialPanel)
    case object(Entity)
    case none
}

protocol HandHost: AnyObject {
    var rootView: UIView { get }
    var launcherVisible: Bool { get }
    func handTarget(at p: CGPoint) -> HandTarget
    func beginPanelDrag(_ panel: SpatialPanel, at p: CGPoint)
    func updatePanelDrag(to p: CGPoint)
    func scalePanelDrag(by k: Float)
    func endPanelDrag()
    func rotateObject(_ e: Entity, by delta: CGPoint)
    func setObjectHeld(_ e: Entity, _ held: Bool)
    func showLauncher(at p: CGPoint)
    func hideLauncher()
}

/// Turns tracked hands into clicks, drags, scrolling and launcher gestures.
final class HandInteraction {
    weak var host: HandHost?
    let overlay: HandOverlayView
    var preferRightHand = true

    private var cursor: CGPoint?
    private var lastTime = CACurrentMediaTime()
    private var pinching = false
    private var hover: UIControl?
    private var dwellTarget: UIControl?
    private var dwellAnchor: CGPoint = .zero
    private var dwellTime: CGFloat = 0
    private var dwellFired: UIControl?
    private var palmTime: CGFloat = 0
    private var palmAnchor: CGPoint?
    private var fistTime: CGFloat = 0
    private var lostTime: CGFloat = 0
    private var castDwell: (point: CGPoint, time: CGFloat, fired: Bool)?
    /// Hold still this long before the ring appears, then the ring fills over `dwellFill`.
    static let dwellWait: CGFloat = 1.0
    static let dwellFill: CGFloat = 1.0
    private let dwellTolerance: CGFloat = 22
    /// The headset button is held down: the centre dot acts like a pinch.
    private(set) var gazeHeld = false
    private var gazePoint: CGPoint?

    static func dwellProgress(_ t: CGFloat) -> CGFloat { max(0, (t - dwellWait) / dwellFill) }

    private enum Grab {
        case panel(SpatialPanel)
        case web(WKWebView, start: CGPoint, offset: CGPoint, time: CFTimeInterval, moved: Bool)
        case cast(CastVideoView, start: CGPoint, time: CFTimeInterval, dragging: Bool)
        case object(Entity, last: CGPoint)
    }
    private var grab: Grab?
    private var twoHandSpan0: CGFloat?

    init(overlay: HandOverlayView) { self.overlay = overlay }

    func reset() {
        if !gazeHeld { endPinch() }
        setHover(nil)
        cursor = nil
        overlay.render(.init())
    }

    // MARK: headset button

    func gazeDown(at p: CGPoint) {
        guard !pinching else { return }
        gazeHeld = true
        gazePoint = p
        beginPinch(at: p, useHover: false)
    }

    func gazeMove(to p: CGPoint) {
        guard gazeHeld else { return }
        gazePoint = p
        continuePinch(at: p, other: nil)
    }

    func gazeUp() {
        guard gazeHeld else { return }
        endPinch(at: gazePoint)
        gazeHeld = false
        gazePoint = nil
    }

    func update(_ hands: [TrackedHand]) {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTime))
        lastTime = now
        guard let host else { return }

        guard !hands.isEmpty else {
            lostTime += dt
            if lostTime > 0.25 {
                if !gazeHeld { endPinch() }
                setHover(nil); cursor = nil
            }
            palmTime = 0; fistTime = 0; dwellTime = 0
            overlay.render(.init(cursor: lostTime > 0.25 ? nil : cursor))
            return
        }
        lostTime = 0

        // The pointer hand: the preferred side, but never an open palm while the other hand is available.
        let preferred: VNChirality = preferRightHand ? .right : .left
        var ordered = hands.sorted { ($0.chirality == preferred ? 0 : 1) < ($1.chirality == preferred ? 0 : 1) }
        if ordered.count > 1, ordered[0].isOpenPalm, !ordered[1].isOpenPalm { ordered.swapAt(0, 1) }
        let hand = ordered[0]
        let other = ordered.count > 1 ? ordered[1] : nil

        let pointing = hand.isPointing
        guard let raw = pointing ? hand.p(.indexTip) : hand.pinchPoint else {
            overlay.render(.init(hands: hands)); return
        }
        if let c = cursor {
            let k: CGFloat = pinching ? 0.45 : 0.6
            cursor = CGPoint(x: c.x + (raw.x - c.x) * k, y: c.y + (raw.y - c.y) * k)
        } else {
            cursor = raw
        }
        let cur = cursor!

        // Pinch with hysteresis so it doesn't flicker at the threshold.
        let ratio = hand.pinchRatio
        if !gazeHeld {
            if !pinching && ratio < 0.38 { beginPinch(at: cur) }
            else if pinching && ratio > 0.55 { endPinch() }
            if pinching { continuePinch(at: cur, other: other) }
        }

        var dwellProgress: CGFloat = 0
        var castTarget: CastVideoView?
        if !pinching {
            let target = host.handTarget(at: cur)
            if case .control(let c) = target { setHover(c) } else { setHover(nil) }
            if case .cast(let v) = target { castTarget = v; v.hover(at: v.convert(cur, from: host.rootView)) }
        }

        // Point at the Mac picture and hold still to click there; move away to arm the next click.
        let dwellNeed = Self.dwellWait + Self.dwellFill
        if pointing, let v = castTarget {
            if var d = castDwell, dist(d.point, cur) < dwellTolerance {
                d.time += dt
                if !d.fired && d.time >= dwellNeed {
                    v.sendPointer({ .click(x: $0, y: $1, right: false) }, at: v.convert(cur, from: host.rootView))
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    d.fired = true
                }
                castDwell = d
                if !d.fired { dwellProgress = Self.dwellProgress(d.time) }
            } else {
                castDwell = (cur, 0, false)
            }
        } else {
            castDwell = nil
        }

        // Point at a control and hold still to press it.
        if pointing, !pinching, let h = hover, h !== dwellFired {
            if h === dwellTarget, dist(dwellAnchor, cur) < dwellTolerance { dwellTime += dt }
            else { dwellTarget = h; dwellTime = 0; dwellAnchor = cur }
            dwellProgress = Self.dwellProgress(dwellTime)
            if dwellTime >= dwellNeed { press(h); dwellFired = h; dwellTime = 0 }
        } else {
            dwellTime = 0
            if hover !== dwellFired { dwellFired = nil }
        }

        // Fist closes the launcher.
        if hands.contains(where: { $0.isFist }) {
            fistTime += dt
            if fistTime > 0.3, host.launcherVisible { host.hideLauncher(); fistTime = -1 }
        } else { fistTime = 0 }

        // Open palm held still opens the launcher around that hand.
        var palmState: (CGPoint, CGFloat, CGFloat)?
        let palmHand = hands.first { $0.isOpenPalm && !(pinching && $0.chirality == hand.chirality) }
        if let ph = palmHand, let center = ph.p(.middleMCP), !host.launcherVisible {
            if let a = palmAnchor, dist(a, center) < ph.size * 0.35 { palmTime += dt } else { palmTime = 0; palmAnchor = center }
            palmState = (center, ph.size * 0.8, palmTime / 0.5)
            if palmTime > 0.5 { host.showLauncher(at: center); palmTime = 0 }
        } else { palmTime = 0; palmAnchor = nil }

        let hot = hover != nil || grab != nil
        overlay.render(.init(hands: hands, cursor: cur, pointing: pointing, pinching: pinching, hot: hot,
                             dwell: dwellProgress, palm: palmState))
    }

    private func setHover(_ c: UIControl?) {
        guard c !== hover else { return }
        hover?.isHighlighted = false
        hover = c
        c?.isHighlighted = true
    }

    private func press(_ c: UIControl) {
        c.isHighlighted = false
        activate(c)
    }

    private func beginPinch(at p: CGPoint, useHover: Bool = true) {
        pinching = true
        twoHandSpan0 = nil
        guard let host else { return }
        // Prefer what the cursor was resting on just before the fingers closed.
        let target: HandTarget = (useHover ? hover.map { .control($0) } : nil) ?? host.handTarget(at: p)
        NSLog("[hands] pinch at \(p) target \(target)")
        switch target {
        case .control(let c):
            press(c)
        case .web(let wv):
            grab = .web(wv, start: p, offset: wv.scrollView.contentOffset, time: CACurrentMediaTime(), moved: false)
        case .cast(let v):
            grab = .cast(v, start: p, time: CACurrentMediaTime(), dragging: false)
        case .panel(let panel):
            host.beginPanelDrag(panel, at: p)
            grab = .panel(panel)
        case .object(let e):
            host.setObjectHeld(e, true)
            grab = .object(e, last: p)
        case .none:
            break
        }
        setHover(nil)
    }

    private func continuePinch(at p: CGPoint, other: TrackedHand?) {
        guard let host, let g = grab else { return }
        switch g {
        case .panel:
            if let o = other, o.pinchRatio < 0.36, let op = o.pinchPoint {
                let span = max(30, dist(p, op))
                if let s0 = twoHandSpan0 { host.scalePanelDrag(by: Float(span / s0)) } else { twoHandSpan0 = span }
            } else {
                twoHandSpan0 = nil
                host.updatePanelDrag(to: p)
            }
        case .web(let wv, let start, let offset, let time, var moved):
            let a = wv.convert(start, from: host.rootView), b = wv.convert(p, from: host.rootView)
            let dy = b.y - a.y, dx = b.x - a.x
            if hypot(dx, dy) > 24 { moved = true }
            if moved {
                let sv = wv.scrollView
                let maxY = max(-sv.adjustedContentInset.top, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
                let maxX = max(0, sv.contentSize.width - sv.bounds.width)
                sv.contentOffset = CGPoint(x: min(max(0, offset.x - dx * 1.5), maxX),
                                           y: min(max(-sv.adjustedContentInset.top, offset.y - dy * 1.5), maxY))
            }
            grab = .web(wv, start: start, offset: offset, time: time, moved: moved)
        case .cast(let v, let start, let time, var dragging):
            // A pinch that moves becomes a mouse drag (select text, move windows).
            let local = v.convert(p, from: host.rootView)
            if !dragging && dist(p, start) > 24 {
                dragging = true
                v.sendPointer(RemoteInput.down, at: v.convert(start, from: host.rootView))
            }
            if dragging { v.sendPointer(RemoteInput.drag, at: local) }
            grab = .cast(v, start: start, time: time, dragging: dragging)
        case .object(let e, let last):
            host.rotateObject(e, by: CGPoint(x: p.x - last.x, y: p.y - last.y))
            grab = .object(e, last: p)
        }
    }

    private func endPinch(at end: CGPoint? = nil) {
        guard pinching else { return }
        pinching = false
        defer { grab = nil; twoHandSpan0 = nil }
        guard let host, let g = grab else { return }
        switch g {
        case .panel: host.endPanelDrag()
        case .web(let wv, let start, _, let time, let moved):
            if !moved && CACurrentMediaTime() - time < 0.8 {
                wv.simulateClick(at: wv.convert(start, from: host.rootView))
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        case .cast(let v, let start, let time, let dragging):
            if dragging {
                v.sendPointer(RemoteInput.up, at: v.convert(end ?? cursor ?? start, from: host.rootView))
            } else if CACurrentMediaTime() - time < 0.8 {
                v.sendPointer({ .click(x: $0, y: $1, right: false) }, at: v.convert(start, from: host.rootView))
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else {
                // Long pinch without moving: right-click.
                v.sendPointer({ .click(x: $0, y: $1, right: true) }, at: v.convert(start, from: host.rootView))
            }
        case .object(let e, _): host.setObjectHeld(e, false)
        }
    }
}