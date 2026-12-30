import Foundation

/// The hard limit in the earbuds' music compressor (NVKEY `0xE106` on the old layout, read only here). Music that the
/// EQ pushes above it is turned down for a moment, the whole mix with it: loud 808s sound blurred ("ducking").
/// Found on the Max V3 TB, 2026-12-26: stock -5 dB; checked by ear with the limit raised (docs/protocol.md).
public struct MusicLimiter: Sendable, Equatable {
    public static let nvkey: UInt16 = 0xE106
    static let length = 960
    /// Highest level that passes untouched, in dB below full scale (0 at most: above that the signal clips).
    public let limitDB: Double

    /// Nil unless the value has the layout we know: 960 bytes, switched on, plausible levels.
    public init?(nvkeyValue v: [UInt8]) {
        guard v.count == Self.length, v[0] == 1 else { return nil }
        guard let threshold = Self.level(v, at: 0x44), let output = Self.level(v, at: 0x50), (-12...12).contains(threshold), (-12...12).contains(output) else { return nil }
        limitDB = min(0, (min(threshold, output) * 10).rounded() / 10)
    }

    /// A level of the compressor in dB: u32 LE, 2^27 = full scale. Nil for silence or outside the data.
    static func level(_ v: [UInt8], at offset: Int) -> Double? {
        guard offset >= 0, offset + 4 <= v.count else { return nil }
        let raw = (0..<4).reduce(UInt32(0)) { $0 | UInt32(v[offset + $1]) << (8 * UInt32($1)) }
        return raw == 0 ? nil : 20 * log10(Double(raw) / 134_217_728)
    }
}

/// How much quieter an EQ has to play so its loudest place stays below the music limiter.
public enum MusicHeadroom {
    /// Where the energy of loud music sits (808s, kick): only here the limiter's own level counts.
    static let bass: ClosedRange<Double> = 25...160
    /// Distance kept to the limit in the bass.
    static let margin = 0.5

    /// Level change in dB (≤ 0) for a response in dB on `PEQFit.grid`: bass `margin` below the limit, nothing above
    /// full scale.
    public static func trim(responseDB: [Double], limitDB: Double) -> Double {
        guard responseDB.count == PEQFit.grid.count else { return 0 }
        let bassPeak = zip(PEQFit.grid, responseDB).filter { bass.contains($0.0) }.map(\.1).max() ?? 0
        let peak = responseDB.max() ?? 0
        let need = min(0, limitDB - margin - bassPeak, -peak)
        // Below what anyone hears, and within the error of the fit: leave the level alone.
        return need > -0.2 ? 0 : (need * 100).rounded() / 100
    }

    /// The same for bands as they are sent with `masterGain`.
    public static func trim(bands: [PEQBand], masterGain: Double, limitDB: Double) -> Double {
        guard let payload = try? AirohaPEQ.realtimePayload(bands, masterGain: 0),
              let sent = StockCurve(nvkeyValue: Array(payload.dropFirst())) else { return 0 }
        return trim(responseDB: sent.responseDB(at: PEQFit.grid).map { $0 + masterGain }, limitDB: limitDB)
    }
}

extension BudsSession {
    /// Reads the music limiter (`0x0A00`, read only). Nil when the key has another layout. The 960 bytes are sometimes
    /// left unanswered or cut short right after connecting, so they are asked for up to `attempts` times.
    public func readMusicLimiter(attempts: Int = 3, timeout: Duration = .seconds(5)) async throws -> MusicLimiter? {
        for _ in 1..<max(1, attempts) {
            do {
                let value = try await readNVKey(MusicLimiter.nvkey, timeout: timeout)
                if let limiter = MusicLimiter(nvkeyValue: value) { return limiter }
            } catch BudsError.timeout {}
        }
        return MusicLimiter(nvkeyValue: try await readNVKey(MusicLimiter.nvkey, timeout: timeout))
    }
}
