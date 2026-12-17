import UIKit

enum XRMode: String { case ar, vr }
enum VRTracking: String { case walk, head }
enum VRWorld: String, CaseIterable {
    case space, cinema, livingRoom, photo360

    var title: String {
        switch self {
        case .space: return "Space"
        case .cinema: return "Cinema"
        case .livingRoom: return "Living room"
        case .photo360: return "360° photo"
        }
    }
}

/// User choices that survive relaunches. Every change posts `AppSettings.changed`.
final class AppSettings {
    static let shared = AppSettings()
    static let changed = Notification.Name("OmniXRSettingsChanged")
    private let d = UserDefaults.standard

    private func get<T>(_ key: String, _ fallback: T) -> T { d.object(forKey: key) as? T ?? fallback }
    private func set(_ key: String, _ value: Any) {
        d.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    var mode: XRMode {
        get { XRMode(rawValue: get("mode", "")) ?? .ar }
        set { set("mode", newValue.rawValue) }
    }
    var glasses: Bool {
        get { get("glasses", false) }
        set { set("glasses", newValue) }
    }
    var vrWorld: VRWorld {
        get { VRWorld(rawValue: get("vrWorld", "")) ?? .space }
        set { set("vrWorld", newValue.rawValue) }
    }
    var vrTracking: VRTracking {
        get { VRTracking(rawValue: get("vrTracking", "")) ?? .walk }
        set { set("vrTracking", newValue.rawValue) }
    }
    var handsOn: Bool {
        get { get("handsOn", true) }
        set { set("handsOn", newValue) }
    }
    var rightHand: Bool {
        get { get("rightHand", true) }
        set { set("rightHand", newValue) }
    }
    /// Distance between the two image centres in the headset, in millimetres.
    var eyeDistanceMM: Double {
        get { get("eyeDistanceMM", 63.0) }
        set { set("eyeDistanceMM", min(max(newValue, 50), 80)) }
    }
    var imageScale: Double {
        get { get("imageScale", 1.0) }
        set { set("imageScale", min(max(newValue, 0.6), 1.2)) }
    }
    /// Moves both images up (negative) or down (positive), in points.
    var verticalOffset: Double {
        get { get("verticalOffset", 0.0) }
        set { set("verticalOffset", min(max(newValue, -120), 120)) }
    }
    /// Bumped whenever a new 360° photo is saved, so the world rebuilds.
    var photoVersion: Int {
        get { get("photoVersion", 0) }
        set { set("photoVersion", newValue) }
    }

    var photoURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("vr360.jpg")
    }

    var usesHeadOnly: Bool { mode == .vr && vrTracking == .head }
    var handsActive: Bool { mode == .ar && handsOn }
}
