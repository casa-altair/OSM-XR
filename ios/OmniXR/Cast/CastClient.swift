import Foundation
import Network
import UIKit

struct MacInfo: Equatable {
    let endpoint: NWEndpoint
    let name: String
    let macID: String?
}

/// Remembers Macs this iPhone has paired with, so pairing happens only once.
final class PhonePairingStore {
    struct RememberedMac: Codable { var name: String; var token: String }

    private let defaults = UserDefaults.standard
    let deviceID: String
    private(set) var macs: [String: RememberedMac]

    init() {
        if let id = defaults.string(forKey: "deviceID") { deviceID = id } else {
            deviceID = UUID().uuidString
            defaults.set(deviceID, forKey: "deviceID")
        }
        if let d = defaults.data(forKey: "pairedMacs"), let m = try? JSONDecoder().decode([String: RememberedMac].self, from: d) {
            macs = m
        } else { macs = [:] }
    }

    func token(for macID: String?) -> String? { macID.flatMap { macs[$0]?.token } }
    func isPaired(_ macID: String?) -> Bool { token(for: macID) != nil }

    func remember(macID: String, name: String, token: String) {
        macs[macID] = RememberedMac(name: name, token: token); save()
    }

    func forget(_ macID: String) { macs[macID] = nil; save() }
    func forgetAll() { macs = [:]; save() }

    private func save() {
        if let d = try? JSONEncoder().encode(macs) { defaults.set(d, forKey: "pairedMacs") }
    }
}

/// Finds OSM-XR Cast on the local network, pairs, and feeds video and audio to the sinks.
final class CastClient {
    enum State: Equatable {
        case idle, searching, connecting, waitingForVideo, live
        case failed(String)
    }

    var onState: ((State) -> Void)?
    var onMacsChanged: (([MacInfo]) -> Void)?

    let video = CastVideoView()
    let audio = CastAudioPlayer()
    let pairing = PhonePairingStore()

    private let queue = DispatchQueue(label: "omnixr.cast.client", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var parser = CastMessageParser()
    private var gotVideo = false
    private var current: MacInfo?
    private(set) var macs: [MacInfo] = []
    private(set) var state: State = .idle
    private(set) var connectedMacID: String?
    private(set) var macAllowsControl = false
    /// Set when the user disconnects on purpose, so we don't immediately reconnect.
    var autoConnectPaused = false

    private func setState(_ s: State) {
        DispatchQueue.main.async {
            self.state = s
            self.onState?(s)
        }
    }

    var isConnected: Bool { state == .waitingForVideo || state == .live }

    func startBrowsing() {
        guard browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: CastProtocol.serviceType, domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let found: [MacInfo] = results.map { r in
                var name = "Mac"
                if case .service(let n, _, _, _) = r.endpoint { name = n }
                var id: String?
                if case .bonjour(let txt) = r.metadata { id = txt[CastProtocol.txtMacID] }
                return MacInfo(endpoint: r.endpoint, name: name, macID: id)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.macs = found
                self.onMacsChanged?(found)
                self.autoConnectIfPossible()
            }
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed(let e) = st { self?.setState(.failed("Can't search the network: \(e.localizedDescription)")) }
        }
        b.start(queue: queue)
        browser = b
        setState(.searching)
    }

    /// Reconnects to a paired Mac as soon as it shows up on the network.
    func autoConnectIfPossible() {
        guard !autoConnectPaused, connection == nil, !isConnected, state != .connecting else { return }
        if let mac = macs.first(where: { pairing.isPaired($0.macID) }) { connect(to: mac, pin: nil) }
    }

    private func retrySoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.autoConnectIfPossible() }
    }

    func connect(to mac: MacInfo, pin: String?) {
        disconnect()
        autoConnectPaused = false
        current = mac
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        let c = NWConnection(to: mac.endpoint, using: params)
        connection = c
        parser = CastMessageParser()
        gotVideo = false
        setState(.connecting)
        let hello = CastProtocol.HelloPayload(pin: pin, token: pin == nil ? pairing.token(for: mac.macID) : nil,
                                              deviceID: pairing.deviceID, deviceName: UIDevice.current.name)
        c.stateUpdateHandler = { [weak self, weak c] st in
            guard let self, let c, c === self.connection else { return }
            switch st {
            case .ready:
                c.send(content: CastProtocol.frame(.hello, CastProtocol.json(hello)), completion: .idempotent)
                self.receive(on: c)
            case .failed(let e):
                self.connection = nil
                self.setState(.failed("Connection failed: \(e.localizedDescription)"))
                self.retrySoon()
            default:
                break
            }
        }
        c.start(queue: queue)
    }

    func disconnect(userInitiated: Bool = false) {
        if userInitiated { autoConnectPaused = true }
        connection?.cancel()
        connection = nil
        connectedMacID = nil
        audio.stop()
        DispatchQueue.main.async { self.video.reset() }
        if userInitiated { setState(.idle) }
    }

    private func receive(on c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, done, error in
            guard let self, c === self.connection else { return }
            if let data, !data.isEmpty {
                self.parser.append(data)
                do {
                    while let (type, payload) = try self.parser.next() { self.handle(type, payload) }
                } catch {
                    self.setState(.failed("The stream got corrupted. Reconnecting…"))
                    self.disconnect(); return
                }
            }
            if done || error != nil {
                self.connection = nil
                self.connectedMacID = nil
                self.audio.stop()
                self.setState(.failed("Mac disconnected"))
                self.retrySoon()
                return
            }
            self.receive(on: c)
        }
    }

    private func handle(_ type: CastProtocol.MessageType?, _ payload: Data) {
        switch type {
        case .accepted:
            if let ok = try? JSONDecoder().decode(CastProtocol.AcceptedPayload.self, from: payload) {
                connectedMacID = ok.macID
                macAllowsControl = ok.canControl
                DispatchQueue.main.async { self.pairing.remember(macID: ok.macID, name: ok.macName, token: ok.token) }
            }
            setState(.waitingForVideo)
            audio.start()
        case .rejected:
            let reason = String(data: payload, encoding: .utf8) ?? "Rejected by Mac"
            if let id = current?.macID { DispatchQueue.main.async { self.pairing.forget(id) } }
            autoConnectPaused = true
            setState(.failed(reason))
            disconnect()
        case .videoConfig:
            if let (sps, pps) = CastProtocol.parseVideoConfig(payload) { video.configure(sps: sps, pps: pps) }
        case .videoFrame:
            guard payload.count > 1 else { return }
            let ok = video.enqueue(avcc: payload.dropFirst(), isKey: payload[payload.startIndex] & 1 == 1)
            if !ok { requestKeyframe() }
            if !gotVideo && ok { gotVideo = true; setState(.live) }
        case .audio:
            audio.enqueue(payload)
        default:
            break
        }
    }

    func requestKeyframe() {
        queue.async { self.connection?.send(content: CastProtocol.frame(.requestKeyframe), completion: .idempotent) }
    }

    func send(_ input: RemoteInput) {
        let data = CastProtocol.frame(.input, CastProtocol.json(input))
        queue.async { self.connection?.send(content: data, completion: .idempotent) }
    }
}
