// Airoha PEQ coefficients (libnative-peq.so) and the DSP_REALTIME_PEQ (0x0E03) payload.
//
// Swift port of PairFree's AirohaPeq.kt (https://github.com/Omega-Destroyer/PairFree,
// android/protocol/.../protocol/airoha/AirohaPeq.kt, commit abfea19cf699), Copyright (c) the PairFree
// authors, GPL-3.0. Same port as tools/airoha_peq.py; both are checked bit for bit against the library's
// own output (shared/fixtures/airoha-peq-vectors.json). FlyEQ is GPL-3.0 (see LICENSE).
//
// Verified on AB1571AM 2026-12-03 (docs/protocol.md): accepted, audible on both buds, frequency and sign
// checked with test tones. The command replaces the active preset curve; it lives in RAM only.

import Foundation

/// One peaking band: frequency in Hz, gain in dB, Q.
public struct PEQBand: Codable, Hashable, Sendable {
    /// Filter shape. The buds only ever get peaking bands (the Airoha library's `band_pass`): shelves and switched-off
    /// bands exist only in the user's curve, which `PEQFit` turns into peaking bands before anything is sent.
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case peaking, lowShelf, highShelf
    }

    public var frequency: Double
    public var gain: Double
    public var q: Double
    public var kind: Kind
    /// Switched off in the editor: kept, but adds nothing to the curve.
    public var enabled: Bool

    public init(frequency: Double, gain: Double, q: Double, kind: Kind = .peaking, enabled: Bool = true) {
        self.frequency = frequency
        self.gain = gain
        self.q = q
        self.kind = kind
        self.enabled = enabled
    }

    /// A band the Airoha library can take as it is: peaking and switched on.
    public var isPlainPeaking: Bool { kind == .peaking && enabled }

    /// Clamped into what the SDK's own screen allows.
    public var clamped: PEQBand {
        PEQBand(frequency: min(max(frequency, AirohaPEQ.frequencyRange.lowerBound), AirohaPEQ.frequencyRange.upperBound),
                gain: min(max(gain, AirohaPEQ.gainRange.lowerBound), AirohaPEQ.gainRange.upperBound),
                q: min(max(q, AirohaPEQ.qRange.lowerBound), AirohaPEQ.qRange.upperBound), kind: kind, enabled: enabled)
    }

    private enum CodingKeys: String, CodingKey { case frequency, gain, q, kind, enabled }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        frequency = try c.decode(Double.self, forKey: .frequency)
        gain = try c.decode(Double.self, forKey: .gain)
        q = try c.decode(Double.self, forKey: .q)
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .peaking
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    /// Only what differs from a plain peaking band is written, so stored EQs and fixtures stay as they were.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(frequency, forKey: .frequency)
        try c.encode(gain, forKey: .gain)
        try c.encode(q, forKey: .q)
        if kind != .peaking { try c.encode(kind, forKey: .kind) }
        if !enabled { try c.encode(enabled, forKey: .enabled) }
    }
}

public enum PEQError: Error, Equatable, Sendable {
    case invalid(String)
    case libraryRefused(code: Int)
}

public enum AirohaPEQ {
    // Limits from the SDK's PEQ screen (PeqFragment): up to 10 bands, gain -12 ... +12 dB.
    public static let maxBands = 10
    public static let gainRange: ClosedRange<Double> = -12...12
    public static let frequencyRange: ClosedRange<Double> = 20...20000
    public static let qRange: ClosedRange<Double> = 0.1...10
    public static let masterRange: ClosedRange<Double> = -12...0

    /// Airoha SDK rate ids (com.airoha.libpeq.constant.Rate).
    public static let rateIDs: [Double: UInt16] = [32000: 0, 44100: 1, 48000: 2, 16000: 3, 8000: 4, 88200: 5, 96000: 6]
    /// Rates sent in the realtime command (the SDK's default, verified on the buds).
    public static let realtimeRates: [Double] = [44100, 48000]
    /// Rates the library has tables for.
    static let libraryRates: Set<Double> = [32000, 44100, 48000, 88200, 96000]

    // MARK: - Payload

    public static func validate(_ bands: [PEQBand], masterGain: Double = 0) throws(PEQError) {
        guard (1...maxBands).contains(bands.count) else { throw .invalid("1 to \(maxBands) bands allowed, not \(bands.count)") }
        for b in bands {
            guard b.isPlainPeaking else { throw .invalid("only peaking bands that are switched on can be sent") }
            guard frequencyRange.contains(b.frequency) else { throw .invalid("frequency \(b.frequency) Hz out of range") }
            guard gainRange.contains(b.gain) else { throw .invalid("gain \(b.gain) dB out of range") }
            guard qRange.contains(b.q) else { throw .invalid("Q \(b.q) out of range") }
        }
        guard masterRange.contains(masterGain) else { throw .invalid("master gain \(masterGain) dB out of range") }
    }

    /// Payload of `0x0E03` as PeqStageRealTimeUpdate builds it:
    /// `00 | block count u16 LE | 00 00 | blocks`, block = `rate id u16 | short count u16 | shorts` (all LE).
    /// `rates`: block order; Flycc's saved slots use 48 kHz first (`PEQSlots.rates`).
    public static func realtimePayload(_ bands: [PEQBand], masterGain: Double = 0,
                                       rates: [Double] = realtimeRates) throws(PEQError) -> [UInt8] {
        try validate(bands, masterGain: masterGain)
        let raw = bands.map { (hz: $0.frequency, gain: $0.gain, width: $0.frequency / $0.q) }
        var out: [UInt8] = [0]
        out += le(UInt16(rates.count))
        out += [0, 0]
        for fs in rates {
            let (code, shorts) = coefficients(sampleRate: fs, bands: raw, masterGain: masterGain)
            guard code == 0, let shorts else { throw .libraryRefused(code: code) }
            out += le(rateIDs[fs]!)
            out += le(UInt16(shorts.count))
            for s in shorts { out += le(UInt16(bitPattern: s)) }
        }
        return out
    }

    /// Inverse of `realtimePayload` (outgoing guard, tests). Nil when malformed.
    public static func parseRealtimePayload(_ p: [UInt8]) -> [(rateID: UInt16, shorts: [Int16])]? {
        guard p.count >= 5, p[0] == 0, p[3] == 0, p[4] == 0 else { return nil }
        let count = Int(u16(p, 1))
        var off = 5
        var blocks: [(UInt16, [Int16])] = []
        for _ in 0..<count {
            guard off + 4 <= p.count else { return nil }
            let rate = u16(p, off)
            let n = Int(u16(p, off + 2))
            off += 4
            guard off + 2 * n <= p.count else { return nil }
            blocks.append((rate, (0..<n).map { Int16(bitPattern: u16(p, off + 2 * $0)) }))
            off += 2 * n
        }
        return off == p.count ? blocks : nil
    }

    // MARK: - Display

    /// Ideal response in dB of the bands at the given frequencies (for drawing; the buds get the quantized version).
    public static func responseDB(_ bands: [PEQBand], at frequencies: [Double], sampleRate fs: Double = 48000) -> [Double] {
        let active = bands.filter(\.enabled).map { (band: $0, c: biquad($0, fs: fs)) }
        return frequencies.map { f in
            let w = 2 * Double.pi * f / fs
            let (cw, sw, c2w, s2w) = (cos(w), sin(w), cos(2 * w), sin(2 * w))
            return active.reduce(0) { sum, x in
                let (b0, b1, b2, a0, a1, a2) = x.c
                let nr = b0 + b1 * cw + b2 * c2w, ni = -(b1 * sw + b2 * s2w)
                let dr = a0 + a1 * cw + a2 * c2w, di = -(a1 * sw + a2 * s2w)
                return sum + 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
            }
        }
    }

    /// RBJ Audio EQ Cookbook biquad (b0, b1, b2, a0, a1, a2), unnormalised. Shelves use Q like Equalizer APO's
    /// `LSC`/`HSC` filters (AutoEQ's shelves), with the same alpha = sin(w0) / (2Q).
    static func biquad(_ b: PEQBand, fs: Double) -> (Double, Double, Double, Double, Double, Double) {
        let a = pow(10, b.gain / 40)
        let w0 = 2 * Double.pi * b.frequency / fs
        let alpha = sin(w0) / (2 * b.q), c = cos(w0)
        switch b.kind {
        case .peaking:
            return (1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a)
        case .lowShelf:
            let s = 2 * sqrt(a) * alpha
            return (a * ((a + 1) - (a - 1) * c + s), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - s),
                    (a + 1) + (a - 1) * c + s, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - s)
        case .highShelf:
            let s = 2 * sqrt(a) * alpha
            return (a * ((a + 1) + (a - 1) * c + s), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - s),
                    (a + 1) - (a - 1) * c + s, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - s)
        }
    }

    // MARK: - Library port

    private static let twoPi = 6.283185307179586
    private static let q23 = 8388608.0
    private static let q22 = 4194304.0
    private static let clampLow = -8388608.0
    private static let clampHigh = 8388607.0
    private static let headroom = 1.19
    private static let roomDB = 18.0618

    /// NativePeq.setParam, setPeqPoint per band, generateCofe, changeRescaleCofe(master), getCofeParam at `sampleRate`.
    /// Bands as (Hz, dB, bandwidth in Hz). Returns the library's code (0, -1 for an unknown rate / no bands,
    /// -10 - i for an unstable band i) and the shorts: band count, per stage b0 b1 b2 a1 a2 as int32 high short
    /// first, then the master gain (Q26) the same way.
    public static func coefficients(sampleRate fs: Double, bands: [(hz: Double, gain: Double, width: Double)],
                                    masterGain: Double) -> (code: Int, shorts: [Int16]?) {
        guard libraryRates.contains(fs), !bands.isEmpty else { return (-1, nil) }
        let n = bands.count
        let tables = Tables(fs: fs)
        var coef: [[Double]] = []
        var resp: [Response] = []
        var recs: [(Int, Double)] = []
        for (i, band) in bands.enumerated() {
            let q = band.hz / band.width
            let w0 = band.hz * twoPi / fs
            let a = pow(10.0, band.gain / 20.0).squareRoot()
            let s = sin(w0)
            let c = cos(w0)
            let alpha = s / (q + q)
            let d1 = alpha / a
            let den = d1 + 1.0
            let b0 = (alpha * a + 1.0) / den
            let b2 = (1.0 - alpha * a) / den
            let a1 = c * -2.0 / den
            let a2 = (1.0 - d1) / den
            if largestPole(a1, a2) > 1.0 { return (-10 - i, nil) }
            coef.append([b0, a1, b2, a1, a2])
            recs.append((i, band.gain))
            resp.append(response(coef[coef.count - 1], tables))
        }
        var prod = resp[0]
        for k in 1..<n { prod = multiply(prod, resp[k]) }
        let pk = peak(prod, fs)
        let peakDB = log10(pk) * 20.0
        let scale = pk < 4.0 ? 1.0 : pk * 0.25
        let order = sortedOrder(recs)
        let sresp = order.map { resp[$0] }
        let scoef = order.map { coef[$0] }

        var out: [[Double]] = []
        var m = numeratorMax(scoef[0])
        var d = scale * m * headroom
        var inv = 1.0 / d
        if inv * peak(sresp[0], fs) > 4.0 {
            m = m < 1.0 ? 1.0 : m
            d = m * scale * headroom
            inv = 1.0 / d
        }
        out.append(quantize(scoef[0], d))
        var cum = 1.0 * m
        prod = sresp[0]
        for k in 1..<n {
            m = numeratorMax(scoef[k])
            prod = multiply(prod, sresp[k])
            let prev = inv
            inv = prev * (1.0 / m)
            if inv * peak(prod, fs) > 4.0 {
                m = m < 1.0 ? 1.0 : m
                inv = prev * (1.0 / m)
            }
            out.append(quantize(scoef[k], m))
            cum *= m
        }

        // change_rescale_cofe, mode 1.
        var lin = pow(10.0, masterGain / 20.0)
        let top: Double
        if pk <= 8.0 {
            let room = roomDB - peakDB
            if room < masterGain { lin = pow(10.0, room / 20.0) }
            top = pk
        } else {
            if masterGain > 0 { lin = 1.0 }
            top = 8.0
        }
        let gain = (clamp(lin * (cum * scale / pk * top * headroom) * 262144.0 + 0.5)).rounded(.down) * pow(2.0, -18)

        var shorts = [Int16](repeating: 0, count: 3 + 10 * n)
        shorts[0] = Int16(n)
        let scales = [2147483648.0, 1073741824.0, 2147483648.0, 1073741824.0, 2147483648.0]
        for (i, st) in out.enumerated() {
            for k in 0..<5 { put(&shorts, 1 + 10 * i + 2 * k, truncToInt32(st[k] * scales[k])) }
        }
        put(&shorts, 1 + 10 * n, truncToInt32(gain * 67108864.0))
        return (0, shorts)
    }

    private struct Response {
        var re: [Double]
        var im: [Double]
    }

    /// calc_z: z^-1 and z^-2 at each whole hertz below fs/2, as libc++'s exp(k log z).
    private struct Tables {
        var r1: [Double], i1: [Double], r2: [Double], i2: [Double]

        init(fs: Double) {
            let n = Int(fs) / 2
            r1 = .init(repeating: 0, count: n); i1 = r1; r2 = r1; i2 = r1
            for f in 0..<n {
                let w = Double(f) * AirohaPEQ.twoPi / fs
                let zr = w == 0.0 ? 1.0 : cos(w)
                let zi = w == 0.0 ? 0.0 : sin(w)
                let lg = log(hypot(zr, zi))
                let th = atan2(zi, zr)
                for k in [-1.0, -2.0] {
                    let re = k * lg - 0.0 * th
                    let im = 0.0 * lg + k * th
                    let e = exp(re)
                    let tr = im == 0.0 ? e : e * cos(im)
                    let ti = im == 0.0 ? im : e * sin(im)
                    if k == -1.0 { r1[f] = tr; i1[f] = ti } else { r2[f] = tr; i2[f] = ti }
                }
            }
        }
    }

    private static func response(_ c: [Double], _ t: Tables) -> Response {
        let (b0, b1, b2, a1, a2) = (c[0], c[1], c[2], c[3], c[4])
        let n = t.r1.count
        var re = [Double](repeating: 0, count: n)
        var im = re
        for f in 0..<n {
            let (r1, i1, r2, i2) = (t.r1[f], t.i1[f], t.r2[f], t.i2[f])
            let nr = b2 * r2 + (b1 * r1 + b0)
            let ni = b1 * i1 + b2 * i2
            let dr = a2 * r2 + (a1 * r1 + 1.0)
            let di = a1 * i1 + a2 * i2
            let den = dr * dr + di * di
            re[f] = (nr * dr + ni * di) / den
            im[f] = (dr * ni - nr * di) / den
        }
        return Response(re: re, im: im)
    }

    private static func multiply(_ p: Response, _ b: Response) -> Response {
        let n = p.re.count
        var re = [Double](repeating: 0, count: n)
        var im = re
        for f in 0..<n {
            re[f] = b.re[f] * p.re[f] + -(b.im[f] * p.im[f])
            im[f] = b.im[f] * p.re[f] + b.re[f] * p.im[f]
        }
        return Response(re: re, im: im)
    }

    private static func peak(_ r: Response, _ fs: Double) -> Double {
        var best = 0.0
        let half = fs * 0.5
        var f = 0
        while half > Double(f) {
            let m = abs((r.re[f] * r.re[f] + r.im[f] * r.im[f]).squareRoot())
            if m > best { best = m }
            f += 1
        }
        return best
    }

    private static func largestPole(_ a1: Double, _ a2: Double) -> Double {
        let disc = a1 * a1 + a2 * -4.0
        if disc < 0 {
            let im = (-disc).squareRoot()
            let re = a1 * -0.5
            return max(abs((re * re + im * -0.5 * (im * -0.5)).squareRoot()), abs((re * re + im * 0.5 * (im * 0.5)).squareRoot()))
        }
        let sd = abs(disc.squareRoot())
        let r1 = (-1.0 * a1 + -sd) * 0.5
        let r2 = (-1.0 * a1 + sd) * 0.5
        return max(abs((r1 * r1 + 0.0).squareRoot()), abs((r2 * r2 + 0.0).squareRoot()))
    }

    private static func numeratorMax(_ c: [Double]) -> Double {
        let m = abs(c[0]) > abs(c[1] * 0.5) ? abs(c[0]) : abs(c[1] * 0.5)
        return m > abs(c[2]) ? m : abs(c[2])
    }

    private static func quantize(_ c: [Double], _ d: Double) -> [Double] {
        [clamp(c[0] / d * q23 + 0.5).rounded(.down) / q23,
         clamp(c[1] / d * q22 + 0.5).rounded(.down) / q22,
         clamp(c[2] / d * q23 + 0.5).rounded(.down) / q23,
         clamp(c[3] * q22 + 0.5).rounded(.down) / q22,
         clamp(c[4] * q23 + 0.5).rounded(.down) / q23]
    }

    private static func clamp(_ v: Double) -> Double {
        if !(v > clampLow) { return clampLow }
        if !(v < clampHigh) { return clampHigh }
        return v
    }

    /// Kotlin's Double.toLong().toInt(): truncate toward zero, keep the low 32 bits.
    private static func truncToInt32(_ v: Double) -> Int32 {
        Int32(truncatingIfNeeded: Int64(v))
    }

    private static func put(_ out: inout [Int16], _ at: Int, _ v: Int32) {
        let u = UInt32(bitPattern: v)
        out[at] = Int16(bitPattern: UInt16(truncatingIfNeeded: u >> 16))
        out[at + 1] = Int16(bitPattern: UInt16(truncatingIfNeeded: u))
    }

    /// The band order: by gain, highest first, as Android's qsort leaves them with the library's
    /// (non-strict) comparator; equal gains by index.
    private static func sortedOrder(_ recs: [(Int, Double)]) -> [Int] {
        var a = recs
        BionicSort.sort(&a) { x, y in Int(y.1 - x.1) }
        let n = a.count
        var groups = [Int](repeating: 0, count: 16)
        var g = 0
        for j in 0..<n {
            groups[g] += 1
            if j + 1 >= n || a[j].1 != a[j + 1].1 { g += 1 }
            if g >= groups.count { break }
        }
        var pos = 0
        for c in groups {
            if c >= 2 {
                var part = Array(a[pos..<(pos + c)])
                BionicSort.sort(&part) { x, y in x.0 - y.0 }
                a.replaceSubrange(pos..<(pos + c), with: part)
                pos += c
            } else if c == 1 {
                pos += 1
            }
        }
        return a.map(\.0)
    }

    private static func le(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private static func u16(_ p: [UInt8], _ i: Int) -> UInt16 { UInt16(p[i]) | UInt16(p[i + 1]) << 8 }
}

/// Android's qsort for short arrays (bionic). The order matters because the library's comparator is not strict.
enum BionicSort {
    static func sort<T>(_ a: inout [T], _ cmp: (T, T) -> Int) {
        let n = a.count
        guard n >= 2 else { return }
        precondition(n < 64, "only short arrays")
        let depth = 2 * ((n | 1).bitWidth - (n | 1).leadingZeroBitCount - 1)
        quicksort(&a, 0, n, nil, depth, cmp)
    }

    private static func quicksort<T>(_ a: inout [T], _ start: Int, _ length: Int, _ firstAncestor: T?, _ depth: Int,
                                     _ cmp: (T, T) -> Int) {
        var lo = start, n = length, ancestor = firstAncestor, limit = depth
        while n > 1 {
            if limit == 0 {
                heapsort(&a, lo, n, cmp)
                return
            }
            let piv: Int
            if n < 8 {
                piv = 0
            } else {
                let e = n / 8
                let x = cmp(a[lo], a[lo + 4 * e]) < 0
                let y = cmp(a[lo], a[lo + 7 * e]) < 0
                piv = x != y ? 0 : ((cmp(a[lo + 4 * e], a[lo + 7 * e]) < 0) != x ? 7 * e : 4 * e)
            }
            limit -= 1
            if let anc = ancestor, cmp(anc, a[lo + piv]) >= 0 {
                a.swapAt(lo, lo + piv)
                var count = 0
                for j in 1..<n {
                    let le = cmp(a[lo], a[lo + j]) >= 0
                    a.swapAt(lo + 1 + count, lo + j)
                    if le { count += 1 }
                }
                a.swapAt(lo, lo + count)
                lo += count + 1
                n -= count + 1
                ancestor = nil
                continue
            }
            a.swapAt(lo, lo + piv)
            var count = 0
            for j in 1..<n {
                let lt = cmp(a[lo + j], a[lo]) < 0
                a.swapAt(lo + 1 + count, lo + j)
                if lt { count += 1 }
            }
            a.swapAt(lo, lo + count)
            if n == 2 { return }
            quicksort(&a, lo, count, ancestor, limit, cmp)
            ancestor = a[lo + count]
            lo += count + 1
            n -= count + 1
        }
    }

    private static func heapsort<T>(_ a: inout [T], _ lo: Int, _ length: Int, _ cmp: (T, T) -> Int) {
        var n = length
        var node = n / 2
        while true {
            if node > 0 {
                node -= 1
            } else {
                n -= 1
                a.swapAt(lo, lo + n)
            }
            var cur = node
            while true {
                var child = 2 * cur + 1
                if child >= n { break }
                if child + 1 < n && cmp(a[lo + child], a[lo + child + 1]) < 0 { child += 1 }
                if cmp(a[lo + cur], a[lo + child]) >= 0 { break }
                a.swapAt(lo + cur, lo + child)
                cur = child
            }
            if n <= 1 { return }
        }
    }
}
