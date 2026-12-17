import Foundation
import ScreenCaptureKit
import CoreMedia

/// Wraps an SCStream that delivers screen frames and (optionally) system audio.
final class ScreenCapturer: NSObject, SCStreamOutput, SCStreamDelegate {
    var onVideo: ((CVPixelBuffer) -> Void)?
    var onAudio: ((CMSampleBuffer) -> Void)?
    var onStopped: ((Error?) -> Void)?

    let videoQueue = DispatchQueue(label: "omnixr.capture.video", qos: .userInteractive)
    private let audioQueue = DispatchQueue(label: "omnixr.capture.audio", qos: .userInteractive)
    private var stream: SCStream?

    func start(filter: SCContentFilter, width: Int, height: Int, fps: Int, audio: Bool) async throws {
        await stop()
        let cfg = SCStreamConfiguration()
        cfg.width = width
        cfg.height = height
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        cfg.queueDepth = 6
        cfg.showsCursor = true
        cfg.scalesToFit = true
        cfg.capturesAudio = audio
        cfg.sampleRate = 48_000
        cfg.channelCount = 2
        cfg.excludesCurrentProcessAudio = true

        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        if audio { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue) }
        try await s.startCapture()
        stream = s
    }

    func stop() async {
        guard let s = stream else { return }
        stream = nil
        try? await s.stopCapture()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        switch type {
        case .screen:
            guard let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = atts.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
                  let pb = sb.imageBuffer else { return }
            onVideo?(pb)
        case .audio:
            onAudio?(sb)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        self.stream = nil
        onStopped?(error)
    }
}

enum AudioPacker {
    /// Converts a ScreenCaptureKit float PCM buffer into the wire format: Int16 interleaved.
    static func pack(_ sb: CMSampleBuffer) -> Data? {
        guard let asbd = sb.formatDescription?.audioStreamBasicDescription,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { return nil }
        let frames = sb.numSamples
        let channels = Int(asbd.mChannelsPerFrame)
        guard frames > 0, channels > 0 else { return nil }
        let nonInterleaved = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0

        var out = Data()
        out.appendBE(UInt32(asbd.mSampleRate))
        out.append(UInt8(channels))
        var pcm = Data(count: frames * channels * 2)
        do {
            try sb.withAudioBufferList { abl, _ in
                pcm.withUnsafeMutableBytes { raw in
                    let dst = raw.bindMemory(to: Int16.self)
                    for c in 0..<channels {
                        let buf = nonInterleaved ? abl[min(c, abl.count - 1)] : abl[0]
                        guard let base = buf.mData?.assumingMemoryBound(to: Float.self) else { continue }
                        let src = nonInterleaved ? base : base.advanced(by: c)
                        let stride = nonInterleaved ? 1 : channels
                        for i in 0..<frames {
                            let v = max(-1, min(1, src[i * stride]))
                            dst[i * channels + c] = Int16(v * 32767)
                        }
                    }
                }
            }
        } catch { return nil }
        out.append(pcm)
        return out
    }
}
