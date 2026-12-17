import Foundation

/// Wire format shared by the Mac sender and the iPhone receiver.
/// Every message on the TCP stream is: [UInt32 big-endian length][UInt8 type][payload],
/// where length counts the type byte plus the payload.
enum CastProtocol {
    static let serviceType = "_omnixr-cast._tcp"
    static let maxMessageSize = 8 * 1024 * 1024

    enum MessageType: UInt8 {
        case hello = 1          // phone -> mac: UTF-8 JSON HelloPayload
        case accepted = 2       // mac -> phone: empty
        case rejected = 3       // mac -> phone: UTF-8 reason
        case videoConfig = 10   // mac -> phone: H.264 SPS + PPS
        case videoFrame = 11    // mac -> phone: [UInt8 flags][AVCC NAL units]
        case audio = 20         // mac -> phone: [UInt32 sampleRate][UInt8 channels][Int16 interleaved PCM]
        case requestKeyframe = 30 // phone -> mac: empty
        case input = 40         // phone -> mac: UTF-8 JSON RemoteInput
    }

    /// Bonjour TXT record key carrying the Mac's stable pairing identity.
    static let txtMacID = "id"

    /// A phone sends either the pairing code (first time) or the token it was given when it paired.
    struct HelloPayload: Codable {
        var pin: String?
        var token: String?
        var deviceID: String
        var deviceName: String
    }

    struct AcceptedPayload: Codable {
        var token: String
        var macID: String
        var macName: String
        var canControl: Bool
    }

    static func json<T: Encodable>(_ v: T) -> Data { (try? JSONEncoder().encode(v)) ?? Data() }

    static func frame(_ type: MessageType, _ payload: Data = Data()) -> Data {
        var out = Data(capacity: payload.count + 5)
        out.appendBE(UInt32(payload.count + 1))
        out.append(type.rawValue)
        out.append(payload)
        return out
    }

    static func videoConfigPayload(sps: Data, pps: Data) -> Data {
        var d = Data()
        d.appendBE(UInt16(sps.count)); d.append(sps)
        d.appendBE(UInt16(pps.count)); d.append(pps)
        return d
    }

    static func parseVideoConfig(_ d: Data) -> (sps: Data, pps: Data)? {
        var r = ByteReader(d)
        guard let sl = r.readUInt16(), let sps = r.read(Int(sl)),
              let pl = r.readUInt16(), let pps = r.read(Int(pl)) else { return nil }
        return (sps, pps)
    }
}

/// Mouse and keyboard events from the phone. Positions are normalized 0...1 within the cast picture.
enum RemoteInput: Codable {
    case move(x: Double, y: Double)
    case down(x: Double, y: Double)
    case drag(x: Double, y: Double)
    case up(x: Double, y: Double)
    case click(x: Double, y: Double, right: Bool)
    case scroll(dx: Double, dy: Double)
    case text(String)
    case key(code: UInt16, command: Bool, shift: Bool, option: Bool, control: Bool)
}

/// macOS virtual key codes (ANSI layout) for keys the phone sends directly.
enum MacKey {
    static let returnKey: UInt16 = 36, tab: UInt16 = 48, space: UInt16 = 49, delete: UInt16 = 51, escape: UInt16 = 53
    static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126

    /// Used when a modifier is held, because shortcuts are matched on key codes, not characters.
    static let letters: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
        "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50, " ": 49,
    ]
}

/// Incrementally splits a TCP byte stream into protocol messages.
struct CastMessageParser {
    private var buffer = Data()

    mutating func append(_ data: Data) { buffer.append(data) }

    /// Returns nil when no complete message is buffered. Throws on a malformed stream.
    mutating func next() throws -> (CastProtocol.MessageType?, Data)? {
        guard buffer.count >= 5 else { return nil }
        let len = buffer.withUnsafeBytes { raw -> Int in
            let b = raw.bindMemory(to: UInt8.self)
            return Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
        }
        guard len >= 1, len <= CastProtocol.maxMessageSize else { throw CastError.malformed }
        guard buffer.count >= 4 + len else { return nil }
        let start = buffer.startIndex
        let type = CastProtocol.MessageType(rawValue: buffer[start + 4])
        let payload = Data(buffer[(start + 5)..<(start + 4 + len)])
        buffer.removeSubrange(start..<(start + 4 + len))
        return (type, payload)
    }
}

enum CastError: Error { case malformed }

struct ByteReader {
    private let data: Data
    private var offset: Int
    init(_ data: Data) { self.data = data; self.offset = data.startIndex }

    var remaining: Data { Data(data[offset...]) }

    mutating func read(_ n: Int) -> Data? {
        guard n >= 0, offset + n <= data.endIndex else { return nil }
        defer { offset += n }
        return Data(data[offset..<(offset + n)])
    }
    mutating func readUInt8() -> UInt8? { read(1).map { $0[$0.startIndex] } }
    mutating func readUInt16() -> UInt16? { read(2).map { $0.reduce(0) { $0 << 8 | UInt16($1) } } }
    mutating func readUInt32() -> UInt32? { read(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } } }
}

extension Data {
    mutating func appendBE(_ v: UInt16) { append(contentsOf: [UInt8(v >> 8), UInt8(v & 0xff)]) }
    mutating func appendBE(_ v: UInt32) {
        append(contentsOf: [UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)])
    }
}
