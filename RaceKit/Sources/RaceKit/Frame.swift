import Foundation

// RACE framing: | 0x05 | type | length u16 LE | id u16 LE | payload |
// length = 2 + payload.count. See docs/protocol.md.

public enum RaceType: UInt8, Sendable {
    case command = 0x5A
    case response = 0x5B
    case commandNoResponse = 0x5C
    case indication = 0x5D

    public var shortName: String {
        switch self {
        case .command: "CMD"
        case .response: "RSP"
        case .commandNoResponse: "CMD_NR"
        case .indication: "IND"
        }
    }
}

public struct RacePacket: Equatable, Sendable {
    public let type: RaceType
    public let id: UInt16
    public let payload: [UInt8]

    public init(type: RaceType, id: UInt16, payload: [UInt8] = []) {
        self.type = type
        self.id = id
        self.payload = payload
    }

    /// Full frame bytes.
    public var bytes: [UInt8] { RaceFrame.encode(type: type, id: id, payload: payload) }
}

public enum RaceFrameError: Error, Equatable, Sendable {
    case notRace
    case lengthMismatch(header: Int, actual: Int)
}

public enum RaceFrame {
    public static let start: UInt8 = 0x05
    public static let headerSize = 6

    public static func encode(type: RaceType, id: UInt16, payload: [UInt8] = []) -> [UInt8] {
        let len = 2 + payload.count
        precondition(len <= 0xFFFF, "payload too long")
        return [start, type.rawValue, UInt8(len & 0xFF), UInt8(len >> 8), UInt8(id & 0xFF), UInt8(id >> 8)] + payload
    }

    /// True if `b` starts with a plausible RACE header.
    public static func looksLikeRace(_ b: [UInt8]) -> Bool {
        b.count >= headerSize && b[0] == start && RaceType(rawValue: b[1]) != nil && length(b) >= 2
    }

    /// Decode exactly one complete frame.
    public static func decode(_ b: [UInt8]) throws(RaceFrameError) -> RacePacket {
        guard looksLikeRace(b), let type = RaceType(rawValue: b[1]) else { throw .notRace }
        let len = length(b)
        guard b.count == 4 + len else { throw .lengthMismatch(header: len, actual: b.count - 4) }
        return RacePacket(type: type, id: UInt16(b[4]) | UInt16(b[5]) << 8, payload: Array(b[6...]))
    }

    static func length(_ b: [UInt8]) -> Int { Int(b[2]) | Int(b[3]) << 8 }
}

public enum StreamItem: Equatable, Sendable {
    case packet(RacePacket)
    case junk([UInt8])
    case incomplete([UInt8])
}

/// Reassembles RACE frames from notification values: one value may hold several
/// frames, one frame may span several values.
public struct RaceStream: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func reset() { buffer.removeAll() }

    public mutating func feed(_ chunk: [UInt8]) -> [StreamItem] {
        var out: [StreamItem] = []
        // A fresh header while a frame is incomplete: the old one is lost.
        if !buffer.isEmpty, RaceFrame.looksLikeRace(chunk) {
            out.append(.incomplete(buffer))
            buffer.removeAll()
        }
        buffer += chunk
        while !buffer.isEmpty {
            if buffer[0] != RaceFrame.start {
                let next = buffer.dropFirst().firstIndex(of: RaceFrame.start) ?? buffer.count
                out.append(.junk(Array(buffer[..<next])))
                buffer.removeFirst(next)
                continue
            }
            guard buffer.count >= RaceFrame.headerSize else { break }
            let len = RaceFrame.length(buffer)
            guard RaceType(rawValue: buffer[1]) != nil, len >= 2 else {
                out.append(.junk([buffer[0]]))
                buffer.removeFirst()
                continue
            }
            guard buffer.count >= 4 + len else { break }
            let frame = Array(buffer[..<(4 + len)])
            buffer.removeFirst(4 + len)
            if let p = try? RaceFrame.decode(frame) { out.append(.packet(p)) }
        }
        return out
    }
}

public func hexString(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
}

public func bytes(fromHex s: String) -> [UInt8]? {
    let clean = s.filter(\.isHexDigit)
    guard clean.count % 2 == 0 else { return nil }
    var out: [UInt8] = []
    out.reserveCapacity(clean.count / 2)
    var i = clean.startIndex
    while i < clean.endIndex {
        let j = clean.index(i, offsetBy: 2)
        guard let v = UInt8(clean[i..<j], radix: 16) else { return nil }
        out.append(v)
        i = j
    }
    return out
}
