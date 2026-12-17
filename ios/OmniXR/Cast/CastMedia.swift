import UIKit
import AVFoundation
import CoreMedia

/// Shows the Mac's H.264 stream with no buffering: every frame is displayed as soon as it arrives.
final class CastVideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    private var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    private var format: CMVideoFormatDescription?
    private let lock = NSLock()
    private var waitingForKey = true
    private var videoSize = CGSize.zero

    /// When on, touches and hand gestures on the picture are sent to the Mac as mouse input.
    var controlEnabled = true
    var onInput: ((RemoteInput) -> Void)?
    private var lastMove: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resizeAspect

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.55
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        drag.maximumNumberOfTouches = 1
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        scroll.minimumNumberOfTouches = 2
        for g in [tap, hold, drag, scroll] { addGestureRecognizer(g) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Maps a point in this view to 0...1 coordinates inside the letterboxed picture.
    func normalized(_ p: CGPoint) -> CGPoint? {
        lock.lock(); let vs = videoSize; lock.unlock()
        guard vs.width > 0, vs.height > 0, bounds.width > 0 else { return nil }
        let k = min(bounds.width / vs.width, bounds.height / vs.height)
        let w = vs.width * k, h = vs.height * k
        let r = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
        guard r.insetBy(dx: -4, dy: -4).contains(p) else { return nil }
        return CGPoint(x: (p.x - r.minX) / w, y: (p.y - r.minY) / h)
    }

    /// Sends a positional event for a point in this view's coordinates.
    func sendPointer(_ make: (Double, Double) -> RemoteInput, at p: CGPoint) {
        guard controlEnabled else { NSLog("[cast] pointer ignored: control off"); return }
        guard let n = normalized(p) else {
            lock.lock(); let vs = videoSize; lock.unlock()
            NSLog("[cast] pointer outside picture p=\(p) bounds=\(bounds.size) video=\(vs)")
            return
        }
        let e = make(Double(n.x), Double(n.y))
        if case .move = e {} else { NSLog("[cast] send \(e)") }
        onInput?(e)
    }

    /// Hover moves are rate-limited; they arrive with every hand-tracking frame.
    func hover(at p: CGPoint) {
        let now = CACurrentMediaTime()
        guard now - lastMove > 1.0 / 30 else { return }
        lastMove = now
        sendPointer(RemoteInput.move, at: p)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        NSLog("[cast] tap at \(g.location(in: self))")
        sendPointer({ .click(x: $0, y: $1, right: false) }, at: g.location(in: self))
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        sendPointer({ .click(x: $0, y: $1, right: true) }, at: g.location(in: self))
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        NSLog("[cast] drag \(g.state.rawValue) at \(p)")
        switch g.state {
        case .began:
            let t = g.translation(in: self)
            let start = CGPoint(x: p.x - t.x, y: p.y - t.y)
            sendPointer(RemoteInput.move, at: start)
            sendPointer(RemoteInput.down, at: start)
            sendPointer(RemoteInput.drag, at: p)
        case .changed: sendPointer(RemoteInput.drag, at: p)
        default: sendPointer(RemoteInput.up, at: p)
        }
    }

    @objc private func scrolled(_ g: UIPanGestureRecognizer) {
        guard controlEnabled, g.state == .changed else { return }
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        onInput?(.scroll(dx: Double(t.x) * 2, dy: Double(t.y) * 2))
    }

    func reset() {
        lock.lock(); format = nil; waitingForKey = true; lock.unlock()
        displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    func configure(sps: Data, pps: Data) {
        var fmt: CMFormatDescription?
        sps.withUnsafeBytes { s in
            pps.withUnsafeBytes { p in
                guard let sp = s.bindMemory(to: UInt8.self).baseAddress, let pp = p.bindMemory(to: UInt8.self).baseAddress else { return }
                let ptrs = [sp, pp]
                let sizes = [sps.count, pps.count]
                CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: 2,
                                                                   parameterSetPointers: ptrs, parameterSetSizes: sizes,
                                                                   nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
            }
        }
        let dims = fmt.map { CMVideoFormatDescriptionGetPresentationDimensions($0, usePixelAspectRatio: true, useCleanAperture: true) } ?? .zero
        lock.lock(); format = fmt; videoSize = dims; lock.unlock()
    }

    /// Returns false when the frame could not be shown and a fresh keyframe is needed.
    func enqueue(avcc: Data, isKey: Bool) -> Bool {
        lock.lock(); let fmt = format
        if isKey { waitingForKey = false }
        let skip = waitingForKey
        lock.unlock()
        guard let fmt, !skip else { return false }

        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
            lock.lock(); waitingForKey = true; lock.unlock()
            return false
        }

        let len = avcc.count
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: len,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: len, flags: 0, blockBufferOut: &block) == noErr, let block else { return false }
        avcc.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: len)
        }
        var sb: CMSampleBuffer?
        var size = len
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: fmt, sampleCount: 1,
                                        sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                                        sampleSizeArray: &size, sampleBufferOut: &sb) == noErr, let sb else { return false }
        if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(atts) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(atts, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        renderer.enqueue(sb)
        return true
    }
}

/// Plays the Mac's PCM audio, dropping audio rather than building up delay.
final class CastAudioPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private let lock = NSLock()
    private var queued = 0
    private var running = false
    var isMuted = false { didSet { player.volume = isMuted ? 0 : 1 } }

    init() { engine.attach(player) }

    func start() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? s.setActive(true)
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        guard running else { return }
        player.stop(); engine.stop()
        running = false; format = nil
        adjustQueued(-queuedCount)
    }

    func enqueue(_ payload: Data) {
        var r = ByteReader(payload)
        guard let rate = r.readUInt32(), let ch = r.readUInt8(), ch > 0 else { return }
        let pcm = r.remaining
        let channels = Int(ch)
        let frames = pcm.count / (2 * channels)
        guard frames > 0 else { return }

        lock.lock(); defer { lock.unlock() }
        if format == nil || format!.sampleRate != Double(rate) || Int(format!.channelCount) != channels {
            guard let f = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: AVAudioChannelCount(channels)) else { return }
            if running { player.stop(); engine.stop() }
            engine.connect(player, to: engine.mainMixerNode, format: f)
            format = f
            adjustQueued(-queuedCount)
            do { try engine.start(); player.play(); running = true } catch { running = false; return }
        }
        guard running, let f = format, queuedCount < 8,
              let buf = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(frames)),
              let out = buf.floatChannelData else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        pcm.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            for c in 0..<channels {
                let dst = out[c]
                for i in 0..<frames { dst[i] = Float(src[i * channels + c]) / 32768 }
            }
        }
        adjustQueued(1)
        player.scheduleBuffer(buf) { [weak self] in self?.adjustQueued(-1) }
    }

    /// Completion handlers can fire from inside player.stop(), so the counter has its own lock.
    private let countLock = NSLock()
    private var queuedCount: Int { countLock.lock(); defer { countLock.unlock() }; return queued }
    private func adjustQueued(_ d: Int) { countLock.lock(); queued = max(0, queued + d); countLock.unlock() }
}
