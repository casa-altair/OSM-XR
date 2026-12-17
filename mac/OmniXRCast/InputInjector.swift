import Foundation
import ApplicationServices
import CoreGraphics

/// Replays the phone's mouse and keyboard events on this Mac. Needs Accessibility permission.
final class InputInjector {
    enum Target { case none, display(CGDirectDisplayID), window(CGWindowID) }

    var target: Target = .none
    private let source = CGEventSource(stateID: .hidSystemState)
    private var leftDown = false
    private var lastClick: (time: TimeInterval, point: CGPoint, count: Int64) = (0, .zero, 0)

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// The area of the screen being cast, in global display coordinates (origin top-left).
    private func castRect() -> CGRect? {
        switch target {
        case .none:
            return nil
        case .display(let id):
            return CGDisplayBounds(id)
        case .window(let id):
            guard let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
                  let bounds = info.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }

    var debugRect: String { castRect().map { "\($0)" } ?? "none (target \(target))" }

    private func point(_ x: Double, _ y: Double) -> CGPoint? {
        guard let r = castRect() else { return nil }
        let cx = min(max(x, 0), 1), cy = min(max(y, 0), 1)
        return CGPoint(x: r.minX + cx * r.width, y: r.minY + cy * r.height)
    }

    func handle(_ e: RemoteInput) {
        switch e {
        case .move(let x, let y):
            guard let p = point(x, y) else { return }
            mouse(leftDown ? .leftMouseDragged : .mouseMoved, p)
        case .down(let x, let y):
            guard let p = point(x, y) else { return }
            leftDown = true
            mouse(.leftMouseDown, p)
        case .drag(let x, let y):
            guard let p = point(x, y) else { return }
            mouse(leftDown ? .leftMouseDragged : .mouseMoved, p)
        case .up(let x, let y):
            guard let p = point(x, y) else { return }
            mouse(.leftMouseUp, p)
            leftDown = false
        case .click(let x, let y, let right):
            guard let p = point(x, y) else { return }
            if right {
                mouse(.rightMouseDown, p, button: .right)
                mouse(.rightMouseUp, p, button: .right)
            } else {
                let now = ProcessInfo.processInfo.systemUptime
                let count: Int64 = now - lastClick.time < 0.6 && hypot(p.x - lastClick.point.x, p.y - lastClick.point.y) < 30
                    ? min(lastClick.count + 1, 3) : 1
                lastClick = (now, p, count)
                mouse(.mouseMoved, p)
                mouse(.leftMouseDown, p, clicks: count)
                mouse(.leftMouseUp, p, clicks: count)
            }
        case .scroll(let dx, let dy):
            CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                    wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0)?.post(tap: .cghidEventTap)
        case .text(let s):
            type(s)
        case .key(let code, let command, let shift, let option, let control):
            var flags: CGEventFlags = []
            if command { flags.insert(.maskCommand) }
            if shift { flags.insert(.maskShift) }
            if option { flags.insert(.maskAlternate) }
            if control { flags.insert(.maskControl) }
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                ev?.flags = flags
                ev?.post(tap: .cghidEventTap)
            }
        }
    }

    private func mouse(_ type: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 1) {
        guard let ev = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        ev.setIntegerValueField(.mouseEventClickState, value: clicks)
        ev.post(tap: .cghidEventTap)
    }

    /// Types arbitrary text (any language, emoji) by attaching the characters to key events.
    private func type(_ s: String) {
        let units = Array(s.utf16)
        var i = 0
        while i < units.count {
            let part = Array(units[i..<min(i + 20, units.count)])
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                ev?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                ev?.post(tap: .cghidEventTap)
            }
            i += 20
        }
    }
}
