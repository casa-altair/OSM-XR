import Foundation
import AppKit
import ScreenCaptureKit
import CoreMedia
import os

private let inputLog = Logger(subsystem: "com.omshree.omnixr.cast", category: "input")

enum CastSource: Hashable {
    case display(CGDirectDisplayID)
    case window(CGWindowID)
}

enum CastQuality: String, CaseIterable, Identifiable {
    case smooth = "720p · 60 fps"
    case sharp = "1080p · 60 fps"
    case battery = "720p · 30 fps"
    var id: String { rawValue }
    var maxWidth: Int { self == .sharp ? 1920 : 1280 }
    var fps: Int { self == .battery ? 30 : 60 }
    var bitrate: Int { self == .sharp ? 14_000_000 : self == .smooth ? 8_000_000 : 4_000_000 }
}

@MainActor
final class CastController: ObservableObject {
    @Published var pin: String
    @Published var status = "Starting…"
    @Published var displays: [SCDisplay] = []
    @Published var windows: [SCWindow] = []
    @Published var selection: CastSource?
    @Published var quality: CastQuality = .smooth
    @Published var includeAudio = true
    @Published var isCapturing = false
    @Published var clientName: String?
    @Published var needsPermission = false
    @Published var pairedDevices: [MacPairingStore.Device] = []
    @Published var canControl = InputInjector.isTrusted
    @Published var allowControl = UserDefaults.standard.object(forKey: "allowControl") as? Bool ?? true {
        didSet { UserDefaults.standard.set(allowControl, forKey: "allowControl") }
    }
    @Published var autoStart = UserDefaults.standard.object(forKey: "autoStart") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoStart, forKey: "autoStart") }
    }

    private let store = MacPairingStore()
    private let server: CastServer
    private let capturer = ScreenCapturer()
    private let pipeline: FramePipeline
    private let injector = InputInjector()
    private var askedForControl = false
    private var trustTimer: Timer?

    init() {
        pin = store.pin
        pairedDevices = store.devices
        server = CastServer(store: store)
        pipeline = FramePipeline(queue: capturer.videoQueue)
        store.onChange = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.pin = self.store.pin
                self.pairedDevices = self.store.devices
            }
        }
        server.canControl = { InputInjector.isTrusted }
        server.onInput = { [weak self] e in Task { @MainActor in self?.handleInput(e) } }
        server.onStateChange = { [weak self] s in Task { @MainActor in self?.status = s } }
        server.onClientAuthenticated = { [weak self] name in
            Task { @MainActor in
                guard let self else { return }
                self.clientName = name
                if self.isCapturing {
                    self.status = "Casting to \(name)"
                } else if self.autoStart, self.selection != nil {
                    await self.start()
                } else {
                    self.status = "\(name) connected. Pick a screen and start casting"
                }
            }
        }
        server.onClientDisconnected = { [weak self] in
            Task { @MainActor in self?.clientName = nil; self?.status = "iPhone disconnected. Waiting for iPhone" }
        }
        let pipeline = self.pipeline
        server.onKeyframeRequest = { pipeline.sendKeyframe() }
        capturer.onStopped = { [weak self] err in
            Task { @MainActor in
                self?.isCapturing = false
                self?.injector.target = .none
                self?.status = err.map { "Capture stopped: \($0.localizedDescription)" } ?? "Capture stopped"
            }
        }
        do { try server.start() } catch { status = "Could not start network: \(error.localizedDescription)" }
        Task { await refreshSources() }
    }

    /// Only affects iPhones that haven't paired yet; paired ones keep working.
    func regeneratePin() { store.regeneratePin() }

    func forget(_ device: MacPairingStore.Device) {
        store.forget(device.id)
        if clientName == device.name { server.disconnectCurrent() }
    }

    func requestControlPermission() {
        InputInjector.requestTrust()
        // macOS gives no callback when the user flips the switch, so poll briefly.
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self else { t.invalidate(); return }
                self.canControl = InputInjector.isTrusted
                if self.canControl { t.invalidate() }
            }
        }
    }

    private func handleInput(_ e: RemoteInput) {
        inputLog.info("input \(String(describing: e), privacy: .public) allow=\(self.allowControl) capturing=\(self.isCapturing) trusted=\(InputInjector.isTrusted) rect=\(self.injector.debugRect, privacy: .public)")
        guard allowControl, isCapturing else { return }
        guard InputInjector.isTrusted else {
            canControl = false
            if !askedForControl { askedForControl = true; requestControlPermission() }
            status = "Allow Accessibility for \(Brand.cast) so your iPhone can control this Mac"
            return
        }
        canControl = true
        injector.handle(e)
    }

    func refreshSources() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            needsPermission = false
            displays = content.displays
            windows = content.windows.filter {
                $0.windowLayer == 0 && ($0.title?.isEmpty == false) && $0.frame.width > 200 && $0.frame.height > 150
                    && $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier
            }.sorted { ($0.owningApplication?.applicationName ?? "") < ($1.owningApplication?.applicationName ?? "") }
            if selection == nil, let d = displays.first { selection = .display(d.displayID) }
        } catch {
            needsPermission = true
            status = "Allow Screen Recording for \(Brand.cast) in System Settings, then reopen the app"
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() async {
        guard let selection else { status = "Pick a screen or window first"; return }
        let filter: SCContentFilter
        var srcSize: CGSize
        var scale: CGFloat = 2
        switch selection {
        case .display(let id):
            guard let d = displays.first(where: { $0.displayID == id }) else { return }
            filter = SCContentFilter(display: d, excludingApplications: [], exceptingWindows: [])
            srcSize = CGSize(width: d.width, height: d.height)
            scale = CGFloat(filter.pointPixelScale)
        case .window(let id):
            guard let w = windows.first(where: { $0.windowID == id }) else { return }
            filter = SCContentFilter(desktopIndependentWindow: w)
            srcSize = w.frame.size
            scale = CGFloat(filter.pointPixelScale)
        }
        let maxW = CGFloat(quality.maxWidth)
        let pixelW = min(maxW, srcSize.width * scale)
        let width = Int(pixelW) & ~1
        let height = Int(pixelW * srcSize.height / max(srcSize.width, 1)) & ~1

        let enc = H264Encoder(bitrate: quality.bitrate, fps: quality.fps)
        let server = self.server
        enc.onEncoded = { config, frame, isKey in server.sendVideo(config: config, frame: frame, isKey: isKey) }
        pipeline.setEncoder(enc)
        let pipeline = self.pipeline
        capturer.onVideo = { pb in pipeline.handle(pb) }
        capturer.onAudio = { sb in if let p = AudioPacker.pack(sb) { server.sendAudio(p) } }

        do {
            try await capturer.start(filter: filter, width: width, height: height, fps: quality.fps, audio: includeAudio)
            switch selection {
            case .display(let id): injector.target = .display(id)
            case .window(let id): injector.target = .window(id)
            }
            isCapturing = true
            status = clientName.map { "Casting to \($0)" } ?? "Casting. Waiting for iPhone"
        } catch {
            status = "Could not start capture: \(error.localizedDescription)"
            await refreshSources()
        }
    }

    func stop() async {
        await capturer.stop()
        pipeline.setEncoder(nil)
        injector.target = .none
        isCapturing = false
        status = clientName.map { "\($0) connected. Not casting" } ?? "Waiting for iPhone"
    }
}

/// Encoder and latest frame, touched only on the capture queue.
final class FramePipeline: @unchecked Sendable {
    private let queue: DispatchQueue
    private var encoder: H264Encoder?
    private var lastFrame: CVPixelBuffer?

    init(queue: DispatchQueue) { self.queue = queue }

    func setEncoder(_ e: H264Encoder?) {
        queue.sync {
            encoder?.invalidate()
            encoder = e
            lastFrame = nil
        }
    }

    /// Called on the capture queue.
    func handle(_ pb: CVPixelBuffer) {
        lastFrame = pb
        encoder?.encode(pb, pts: CMClockGetTime(CMClockGetHostTimeClock()))
    }

    /// A static screen produces no new frames, so a newly connected phone gets the last frame re-encoded as a keyframe.
    func sendKeyframe() {
        queue.async {
            guard let enc = self.encoder else { return }
            enc.requestKeyframe()
            if let last = self.lastFrame { enc.encode(last, pts: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
    }
}
