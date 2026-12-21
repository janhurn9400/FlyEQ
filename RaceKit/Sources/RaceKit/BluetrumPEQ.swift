import Foundation

/// Bluetrum custom-EQ coefficient math and the `EQ0#` online-EQ frame builder (BT892x/BT893x, e.g. Pro 3 SE).
///
/// Ported from **AirReps Studio** (MIT): `src/lib/peq.ts` `designBiquad` (RBJ Audio EQ Cookbook, matching
/// `libnative-peq.so band_pass`) and `src/lib/bluetrum.ts` `encodeBluetrumBiquad` / `buildBluetrumEqFrame`
/// (verified there against `libplatform.a(audio_eq.o) bass_treble_coef_cal_ext` and `bsp_eq.c`). Checked byte-for-byte
/// against `shared/fixtures/bluetrum-eq-vectors.json`, which is generated from Studio's own code. The EQ capability
/// bytes it builds for were confirmed on real hardware (EQ1* = Q27, 12 bands; see `Bluetrum.parseEqCaps`).
///
/// **REFERENCE / UN-ARMED.** This only *builds* the frame bytes. It is wired to no transport, is on no outgoing
/// allowlist (`Bluetrum.Guard` still allows only the four read queries and the three approved ANC writes), and is
/// never sent to earbuds. The `EQ0#` write needs user approval and a hardware test before it may be armed
/// (CLAUDE.md hard rules 3/6/7; `docs/protocol.md` → "Approved write commands"). The FOT/OTA magic is never sent.
public extension Bluetrum {
    static let eqSampleRate = 44100

    enum BandType: String, Sendable { case peaking, lowshelf, highshelf }

    struct EQBand: Sendable, Equatable {
        public var freq: Double, gain: Double, q: Double
        public var type: BandType, enabled: Bool
        public init(freq: Double, gain: Double, q: Double, type: BandType = .peaking, enabled: Bool = true) {
            self.freq = freq; self.gain = gain; self.q = q; self.type = type; self.enabled = enabled
        }
    }

    /// JavaScript `Math.round`: round half toward +infinity (`floor(x + 0.5)`). Not Swift's round-half-away-from-zero
    /// and not banker's rounding; the port must match Studio bit-for-bit (e.g. `jsRound(-2.5) == -2`).
    static func jsRound(_ x: Double) -> Int { Int(floor(x + 0.5)) }

    /// RBJ cookbook biquad, normalised by a0. Returns (b0, b1, b2, a1, a2).
    static func designBiquad(_ band: EQBand, sampleRate: Int = eqSampleRate) -> (Double, Double, Double, Double, Double) {
        if !band.enabled || abs(band.gain) < 0.001 { return (1, 0, 0, 0, 0) }
        let sr = Double(sampleRate)
        let freq = max(10, min(sr * 0.45, band.freq))
        let q = max(0.1, min(20, band.q))
        let w0 = (2 * Double.pi * freq) / sr
        let cosW0 = cos(w0), sinW0 = sin(w0)
        let a = pow(10, band.gain / 40)
        let alpha = sinW0 / (2 * q)
        let b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double
        switch band.type {
        case .lowshelf:
            let t = 2 * a.squareRoot() * alpha
            b0 = a * (a + 1 - (a - 1) * cosW0 + t)
            b1 = 2 * a * (a - 1 - (a + 1) * cosW0)
            b2 = a * (a + 1 - (a - 1) * cosW0 - t)
            a0 = a + 1 + (a - 1) * cosW0 + t
            a1 = -2 * (a - 1 + (a + 1) * cosW0)
            a2 = a + 1 + (a - 1) * cosW0 - t
        case .highshelf:
            let t = 2 * a.squareRoot() * alpha
            b0 = a * (a + 1 + (a - 1) * cosW0 + t)
            b1 = -2 * a * (a - 1 + (a + 1) * cosW0)
            b2 = a * (a + 1 + (a - 1) * cosW0 - t)
            a0 = a + 1 - (a - 1) * cosW0 + t
            a1 = 2 * (a - 1 - (a + 1) * cosW0)
            a2 = a + 1 - (a - 1) * cosW0 - t
        case .peaking:
            b0 = 1 + alpha * a
            b1 = -2 * cosW0
            b2 = 1 - alpha * a
            a0 = 1 + alpha / a
            a1 = -2 * cosW0
            a2 = 1 - alpha / a
        }
        return (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
    }

    private static func clamp32(_ v: Double) -> Int32 {
        Int32(max(-0x7FFF_FFFF, min(0x7FFF_FFFF, jsRound(v))))
    }

    /// One band as 5 int32 words `[+b0, +b2, -a1, +b1, -a2]`. Scale 2^27 (EQ1*/pv1) or 2^23 (EQ0*/pv0).
    static func encodeBiquad(_ band: EQBand, sampleRate: Int = eqSampleRate, protocolVersion: Int = 1) -> [Int32] {
        let shift = protocolVersion == 1 ? 27 : 23
        let scale = Double(1 << shift)
        if !band.enabled || abs(band.gain) < 0.01 { return [Int32(1 << shift), 0, 0, 0, 0] }
        let (b0, b1, b2, a1, a2) = designBiquad(band, sampleRate: sampleRate)
        return [clamp32(b0 * scale), clamp32(b2 * scale), clamp32(-a1 * scale), clamp32(b1 * scale), clamp32(-a2 * scale)]
    }

    /// Build the full `EQ0#` frame. **REFERENCE ONLY** — not sent, not allowlisted.
    static func buildEQFrame(_ bands: [EQBand], protocolVersion: Int = 1, maxBands: Int = 12,
                             preGainDb: Double? = nil, sampleRate: Int = eqSampleRate, bandNum: Int = 0) -> [UInt8] {
        let cap = max(1, min(12, maxBands))
        let used = Array(bands.prefix(cap))
        precondition(!used.isEmpty, "Bluetrum EQ requires at least 1 band.")
        let n = used.count

        var maxBoost = 0.0
        for b in used where b.enabled && b.gain > maxBoost { maxBoost = b.gain }
        let gainDb = preGainDb ?? (maxBoost > 0 ? -min(12, maxBoost) : 0)
        let totalGainQ23 = UInt32(max(1, min(0x07FF_FFFF, jsRound(pow(10, gainDb / 20) * Double(1 << 23)))))

        let size = 14 + n * 20
        var body = [UInt8](repeating: 0, count: 4 + size)
        body[0] = 0x45; body[1] = 0x51; body[2] = 0x30; body[3] = 0x23  // "EQ0#"
        body[4] = UInt8(size & 0xFF); body[5] = UInt8((size >> 8) & 0xFF)
        body[6] = UInt8(bandNum & 0xFF)
        body[7] = UInt8(n & 0xFF)
        body[14] = UInt8(totalGainQ23 & 0xFF)
        body[15] = UInt8((totalGainQ23 >> 8) & 0xFF)
        body[16] = UInt8((totalGainQ23 >> 16) & 0xFF)
        body[17] = UInt8((totalGainQ23 >> 24) & 0xFF)

        var off = 18
        for band in used {
            for word in encodeBiquad(band, sampleRate: sampleRate, protocolVersion: protocolVersion) {
                let u = UInt32(bitPattern: word)
                body[off] = UInt8(u & 0xFF); body[off + 1] = UInt8((u >> 8) & 0xFF)
                body[off + 2] = UInt8((u >> 16) & 0xFF); body[off + 3] = UInt8((u >> 24) & 0xFF)
                off += 4
            }
        }
        let crc = crc16(body[0..<body.count])
        body.append(UInt8(crc & 0xFF))
        body.append(UInt8(crc >> 8))
        return body
    }
}
