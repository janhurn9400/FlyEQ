import Foundation

// Two read-only queries from the Airoha SDK, verified on AB1571AM with the CLI on 2026-12-08 (docs/protocol.md,
// "Read-only SDK commands"). Android mirror: `AudioLink.kt`; fixtures: shared/fixtures/sdk-queries.json.

/// What the buds report about the Bluetooth audio stream (`0x0CCF` GET_A2DP_PARAMETER). Valid only while audio
/// plays; without a stream the status byte is 1 and the rest is left over from an earlier answer.
public struct AudioLink: Equatable, Sendable {
    public enum Codec: Equatable, Sendable {
        case sbc, aac, other(UInt8)

        public var name: String {
            switch self {
            case .sbc: "SBC"
            case .aac: "AAC"
            case .other(let v): String(format: "Codec 0x%02X", v)
            }
        }
    }

    public var codec: Codec
    /// Bits per second.
    public var bitRate: Int
    /// Microseconds.
    public var latency: Int

    /// From the answer payload: status, preferred rate, latency u32 LE (µs), codec, min/max bitpool, bit rate u32 LE.
    public init?(payload d: [UInt8]) {
        guard d.count == 13, d[0] == 0 else { return nil }
        func u32(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }
        latency = u32(2)
        codec = switch d[6] { case 0: .sbc; case 2: .aac; default: .other(d[6]) }
        bitRate = u32(9)
    }

    public init(codec: Codec, bitRate: Int, latency: Int) {
        self.codec = codec
        self.bitRate = bitRate
        self.latency = latency
    }

    /// e.g. "AAC · 256 kbit/s · 140 ms" (bit rate left out when the buds report none).
    public var summary: String {
        var parts = [codec.name]
        if bitRate > 0 { parts.append("\(bitRate / 1000) kbit/s") }
        parts.append("\(Int((Double(latency) / 1000).rounded())) ms")
        return parts.joined(separator: " · ")
    }
}

/// The firmware build (`0x1E08` GET_BUILD_VERSION_INFO): three NUL-padded ASCII fields after a status byte.
public struct BuildInfo: Equatable, Sendable, Codable {
    /// e.g. `ab157x_evk`.
    public var board: String
    /// Airoha SDK version plus the maker's tag, e.g. `IoT_SDK_for_BT_Audio_V3.10.0.c43sp_YFY_1`.
    public var sdk: String
    /// As the buds give it, e.g. `2026/06/15 15:05:39 GMT +08:00`.
    public var buildTime: String

    public init?(payload d: [UInt8]) {
        guard d.count >= 1 + 16 + 48 + 48, d[0] == 0 else { return nil }
        func text(_ from: Int, _ count: Int) -> String {
            let bytes = d[from..<(from + count)].prefix { $0 != 0 }
            return String(decoding: bytes.filter { (32..<127).contains($0) }, as: UTF8.self)
        }
        board = text(1, 16)
        sdk = text(17, 48)
        buildTime = text(65, 48)
        guard !sdk.isEmpty || !buildTime.isEmpty else { return nil }
    }

    /// The SDK version alone, e.g. `3.10.0` (nil when the text has no `V<digits>`).
    public var sdkVersion: String? {
        guard let r = sdk.range(of: #"V\d+(\.\d+)*"#, options: .regularExpression) else { return nil }
        return String(sdk[r].dropFirst())
    }

    /// The build date as `2026-06-15` (nil when the text has another form).
    public var buildDate: String? {
        guard let r = buildTime.range(of: #"^\d{4}/\d{2}/\d{2}"#, options: .regularExpression) else { return nil }
        return buildTime[r].replacingOccurrences(of: "/", with: "-")
    }

    /// e.g. "2026-06-15 · SDK 3.10.0".
    public var summary: String {
        [buildDate, sdkVersion.map { "SDK \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}
