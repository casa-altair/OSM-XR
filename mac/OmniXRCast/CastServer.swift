import Foundation
import Network

/// Advertises the Mac over Bonjour and serves one authenticated iPhone at a time.
final class CastServer {
    var onStateChange: ((String) -> Void)?
    var onClientAuthenticated: ((String) -> Void)?
    var onClientDisconnected: (() -> Void)?
    var onKeyframeRequest: (() -> Void)?
    var onInput: ((RemoteInput) -> Void)?
    var canControl: () -> Bool = { false }

    private let queue = DispatchQueue(label: "omnixr.cast.server")
    private var listener: NWListener?
    private var client: NWConnection?
    private var parser = CastMessageParser()
    private var authenticated = false
    private var inFlight = 0
    private var waitingForKeyframe = false
    private let store: MacPairingStore
    private let macName = Host.current().localizedName ?? "Mac"

    init(store: MacPairingStore) { self.store = store }

    func start() throws {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = true
        let l = try NWListener(using: params)
        l.service = NWListener.Service(name: macName, type: CastProtocol.serviceType, domain: nil,
                                       txtRecord: NWTXTRecord([CastProtocol.txtMacID: store.macID]))
        l.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.onStateChange?("Waiting for iPhone")
            case .failed(let e): self?.onStateChange?("Network error: \(e.localizedDescription)")
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: queue)
        listener = l
    }

    private func accept(_ c: NWConnection) {
        dropClient()
        client = c
        parser = CastMessageParser()
        authenticated = false
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, c === self.client else { return }
            switch state {
            case .failed, .cancelled: self.dropClient()
            default: break
            }
        }
        c.start(queue: queue)
        receive(on: c)
    }

    private func receive(on c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
            guard let self, c === self.client else { return }
            if let data, !data.isEmpty {
                self.parser.append(data)
                do {
                    while let (type, payload) = try self.parser.next() { self.handle(type, payload, on: c) }
                } catch { self.dropClient(); return }
            }
            if done || error != nil { self.dropClient(); return }
            self.receive(on: c)
        }
    }

    private func handle(_ type: CastProtocol.MessageType?, _ payload: Data, on c: NWConnection) {
        switch type {
        case .hello:
            guard let hello = try? JSONDecoder().decode(CastProtocol.HelloPayload.self, from: payload) else {
                reject(c, "Unsupported app version"); return
            }
            let token: String
            if let t = hello.token, store.verify(token: t, deviceID: hello.deviceID, name: hello.deviceName) {
                token = t
            } else if let p = hello.pin, p == store.pin {
                token = store.pair(deviceID: hello.deviceID, name: hello.deviceName)
            } else {
                reject(c, hello.token != nil && hello.pin == nil ? "This iPhone is no longer paired. Type the code from the Mac" : "Wrong code")
                return
            }
            authenticated = true
            inFlight = 0
            waitingForKeyframe = true
            let ok = CastProtocol.AcceptedPayload(token: token, macID: store.macID, macName: macName, canControl: canControl())
            c.send(content: CastProtocol.frame(.accepted, CastProtocol.json(ok)), completion: .idempotent)
            onClientAuthenticated?(hello.deviceName)
            onKeyframeRequest?()
        case .requestKeyframe:
            if authenticated { waitingForKeyframe = true; onKeyframeRequest?() }
        case .input:
            if authenticated, let e = try? JSONDecoder().decode(RemoteInput.self, from: payload) { onInput?(e) }
        default:
            break
        }
    }

    private func reject(_ c: NWConnection, _ reason: String) {
        c.send(content: CastProtocol.frame(.rejected, Data(reason.utf8)), completion: .contentProcessed { _ in c.cancel() })
    }

    func disconnectCurrent() { queue.async { self.dropClient() } }

    private func dropClient() {
        guard let c = client else { return }
        client = nil
        let wasAuthed = authenticated
        authenticated = false
        c.cancel()
        if wasAuthed { onClientDisconnected?() }
    }

    /// Video frames are dropped when the network falls behind. After a drop we wait for the
    /// next keyframe so the phone never decodes a frame whose reference is missing.
    func sendVideo(config: Data?, frame: Data, isKey: Bool) {
        queue.async {
            guard self.authenticated, let c = self.client else { return }
            if !isKey && (self.waitingForKeyframe || self.inFlight > 4) {
                if !self.waitingForKeyframe { self.waitingForKeyframe = true; self.onKeyframeRequest?() }
                return
            }
            if isKey { self.waitingForKeyframe = false }
            var data = Data()
            if let config { data.append(CastProtocol.frame(.videoConfig, config)) }
            data.append(CastProtocol.frame(.videoFrame, frame))
            self.push(data, on: c)
        }
    }

    func sendAudio(_ payload: Data) {
        queue.async {
            guard self.authenticated, let c = self.client, self.inFlight < 12 else { return }
            self.push(CastProtocol.frame(.audio, payload), on: c)
        }
    }

    private func push(_ data: Data, on c: NWConnection) {
        inFlight += 1
        c.send(content: data, completion: .contentProcessed { [weak self] _ in
            self?.queue.async { self?.inFlight -= 1 }
        })
    }
}
