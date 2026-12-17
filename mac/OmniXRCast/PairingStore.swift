import Foundation
import CryptoKit

/// Remembers which iPhones are paired. Only a hash of each device token is stored.
final class MacPairingStore: @unchecked Sendable {
    struct Device: Codable, Identifiable, Equatable {
        var id: String          // the phone's device ID
        var name: String
        var tokenHash: String
        var paired: Date
    }

    var onChange: (() -> Void)?

    private let lock = NSLock()
    private let defaults = UserDefaults.standard
    private enum Key { static let macID = "macID", pin = "pairingPin", devices = "pairedDevices" }

    let macID: String
    private var _pin: String
    private var _devices: [Device]

    init() {
        if let id = defaults.string(forKey: Key.macID) { macID = id } else {
            macID = UUID().uuidString
            defaults.set(macID, forKey: Key.macID)
        }
        if let p = defaults.string(forKey: Key.pin), p.count == 6 { _pin = p } else {
            _pin = Self.randomPin()
            defaults.set(_pin, forKey: Key.pin)
        }
        if let data = defaults.data(forKey: Key.devices), let list = try? JSONDecoder().decode([Device].self, from: data) {
            _devices = list
        } else { _devices = [] }
    }

    var pin: String { lock.lock(); defer { lock.unlock() }; return _pin }
    var devices: [Device] { lock.lock(); defer { lock.unlock() }; return _devices }

    func regeneratePin() {
        lock.lock(); _pin = Self.randomPin(); defaults.set(_pin, forKey: Key.pin); lock.unlock()
        onChange?()
    }

    /// Pairs (or re-pairs) a device and returns the token it must present next time.
    func pair(deviceID: String, name: String) -> String {
        let token = Self.randomToken()
        lock.lock()
        _devices.removeAll { $0.id == deviceID }
        _devices.append(Device(id: deviceID, name: name, tokenHash: Self.hash(token), paired: Date()))
        saveLocked()
        lock.unlock()
        onChange?()
        return token
    }

    func verify(token: String, deviceID: String, name: String) -> Bool {
        let h = Self.hash(token)
        lock.lock(); defer { lock.unlock() }
        guard let i = _devices.firstIndex(where: { $0.id == deviceID && $0.tokenHash == h }) else { return false }
        if _devices[i].name != name { _devices[i].name = name; saveLocked() }
        return true
    }

    func forget(_ id: String) {
        lock.lock(); _devices.removeAll { $0.id == id }; saveLocked(); lock.unlock()
        onChange?()
    }

    private func saveLocked() {
        if let data = try? JSONEncoder().encode(_devices) { defaults.set(data, forKey: Key.devices) }
    }

    static func randomPin() -> String { String(format: "%06d", Int.random(in: 0..<1_000_000)) }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    private static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
