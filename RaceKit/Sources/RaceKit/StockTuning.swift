import Foundation

/// A preset's factory tuning as the buds store it (NVKEY `0xE410 + preset`, read with `0x0A00`):
/// a cascade of biquads per sample rate plus a master gain, in the same block format as `0x0E03`.
/// See docs/protocol.md, "Factory tuning".
public struct StockCurve: Codable, Hashable, Sendable {
    public struct Stage: Codable, Hashable, Sendable {
        public var b0, b1, b2, a1, a2: Double
    }

    public var stages: [Stage]
    public var gain: Double
    public var sampleRate: Double

    public static let nvkeyBase: UInt16 = 0xE410
    /// Old layout (AB155x/1562, Airoha SDK `PeqStageReadAudiPath`): audio path key pointing at the group list.
    public static let oldAudioPathKey: UInt16 = 0xF233

    /// The group list key from `0xF233`: `count u16 | (type u16 | key u16)…`, the entry with type 0 (A2DP); the SDK
    /// falls back to `0xF234` when there is none or the key is empty. Nil when malformed.
    public static func oldLayoutGroupList(_ d: [UInt8]) -> UInt16? {
        if d.isEmpty || d.allSatisfy({ $0 == 0 }) { return 0xF234 }
        guard d.count >= 2 else { return nil }
        let n = Int(d[0]) | Int(d[1]) << 8
        guard d.count >= 2 + 4 * n else { return nil }
        for i in 0..<n {
            let o = 2 + 4 * i
            if (Int(d[o]) | Int(d[o + 1]) << 8) == 0 { return UInt16(d[o + 2]) | UInt16(d[o + 3]) << 8 }
        }
        return 0xF234
    }

    init(stages: [Stage], gain: Double, sampleRate: Double) {
        self.stages = stages
        self.gain = gain
        self.sampleRate = sampleRate
    }

    /// Parses an NVKEY value (without the 2 length bytes): `block count u16 | 00 00 | blocks`.
    /// Uses the 48 kHz block, else the first one.
    public init?(nvkeyValue v: [UInt8]) {
        func u16(_ at: Int) -> Int? { at + 1 < v.count ? Int(v[at]) | Int(v[at + 1]) << 8 : nil }
        guard let count = u16(0), count >= 1, count <= 8, v.count >= 4, v[2] == 0, v[3] == 0 else { return nil }
        var off = 4
        var blocks: [(rate: Int, shorts: [Int16])] = []
        for _ in 0..<count {
            guard let rate = u16(off), let n = u16(off + 2), off + 4 + 2 * n <= v.count else { return nil }
            off += 4
            let shorts = (0..<n).map { Int16(bitPattern: UInt16(v[off + 2 * $0]) | UInt16(v[off + 2 * $0 + 1]) << 8) }
            off += 2 * n
            blocks.append((rate, shorts))
        }
        guard let block = blocks.first(where: { $0.rate == 2 }) ?? blocks.first,
              let fs = AirohaPEQ.rateIDs.first(where: { Int($0.value) == block.rate })?.key else { return nil }
        let s = block.shorts
        guard let n = s.first.map(Int.init), n >= 1, n <= 20, s.count == 3 + 10 * n else { return nil }
        func i32(_ at: Int) -> Double { Double(Int32(bitPattern: UInt32(UInt16(bitPattern: s[at])) << 16 | UInt32(UInt16(bitPattern: s[at + 1])))) }
        stages = (0..<n).map { i in
            let b = 1 + 10 * i
            return Stage(b0: i32(b) / 2147483648, b1: i32(b + 2) / 1073741824, b2: i32(b + 4) / 2147483648,
                         a1: i32(b + 6) / 1073741824, a2: i32(b + 8) / 2147483648)
        }
        gain = i32(1 + 10 * n) / 67108864
        sampleRate = fs
        guard gain > 0 else { return nil }
    }

    /// The stages read back as peaking bands (frequency from the denominator, which is exact; gain and Q are
    /// estimates, Airoha's filter design differs slightly from RBJ). Used as a start for `PEQFit`, which then
    /// matches the curve closely. Stages that cannot be read as a peaking band are left out.
    public var peakingEstimate: [PEQBand] {
        stages.compactMap { st in
            guard abs(st.a1) > 1e-9, abs(1 + st.a2) > 1e-9 else { return nil }
            let m = st.b1 / st.a1
            let (b0, b2) = (st.b0 * m, st.b2 * m)
            let d = 2 / (1 + st.a2)
            let alphaOverA = d - 1
            let w0 = acos(max(-1, min(1, -st.a1 * d / 2)))
            let alphaTimesA = (b0 - b2) * d / 2
            guard alphaOverA > 0, alphaTimesA > 0 else { return nil }
            let a = sqrt(alphaTimesA / alphaOverA), alpha = sqrt(alphaTimesA * alphaOverA)
            let band = PEQBand(frequency: w0 * sampleRate / (2 * .pi), gain: 40 * log10(a), q: sin(w0) / (2 * alpha))
            guard band.frequency.isFinite, band.gain.isFinite, band.q.isFinite else { return nil }
            return band.clamped
        }
    }

    /// Identifies this tuning in shared presets (`SharedPreset.Origin`): FNV-1a 32 over the sample rate (u32 LE), the
    /// stage count (u8), each stage's b0 b1 b2 a1 a2 as stored (i32 LE: b0, b2, a2 × 2³¹; b1, a1 × 2³⁰) and the master
    /// gain (i32 LE, × 2²⁶). The values are the stored integers, so both apps get the same number.
    public var fingerprint: UInt32 {
        var h: UInt32 = 0x811C9DC5
        func add(_ bytes: [UInt8]) { for b in bytes { h = (h ^ UInt32(b)) &* 0x0100_0193 } }
        func i32(_ v: Double, _ scale: Double) -> [UInt8] {
            let x = UInt32(bitPattern: Int32(truncatingIfNeeded: Int64((v * scale).rounded())))
            return [UInt8(x & 0xFF), UInt8(x >> 8 & 0xFF), UInt8(x >> 16 & 0xFF), UInt8(x >> 24)]
        }
        let rate = UInt32(sampleRate.rounded())
        add([UInt8(rate & 0xFF), UInt8(rate >> 8 & 0xFF), UInt8(rate >> 16 & 0xFF), UInt8(rate >> 24)])
        add([UInt8(stages.count)])
        for st in stages {
            add(i32(st.b0, 2147483648) + i32(st.b1, 1073741824) + i32(st.b2, 2147483648) + i32(st.a1, 1073741824) + i32(st.a2, 2147483648))
        }
        add(i32(gain, 67108864))
        return h
    }

    /// Magnitude response in dB (master gain included).
    public func responseDB(at frequencies: [Double]) -> [Double] {
        frequencies.map { f in
            let w = 2 * Double.pi * f / sampleRate
            let (c1, s1, c2, s2) = (cos(w), sin(w), cos(2 * w), sin(2 * w))
            var db = 20 * log10(gain)
            for st in stages {
                let nr = st.b0 + st.b1 * c1 + st.b2 * c2, ni = -(st.b1 * s1 + st.b2 * s2)
                let dr = 1 + st.a1 * c1 + st.a2 * c2, di = -(st.a1 * s1 + st.a2 * s2)
                db += 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
            }
            return db
        }
    }
}

/// Fits a target magnitude curve with peaking bands inside the chip's limits (Levenberg–Marquardt on a log
/// frequency grid). Used to send "factory tuning + user curve" through `0x0E03`, which takes at most 10 bands.
public enum PEQFit {
    /// 20 Hz … 20 kHz, log spaced.
    public static let grid: [Double] = (0..<96).map { 20 * pow(1000, Double($0) / 95) }

    /// Factory tuning plus the user's bands, as at most `maxBands` peaking bands.
    /// Tries two starts (an even spread, the factory stages read back as bands) and keeps the closest fit: from the
    /// factory stages an unchanged custom EQ matches its preset within about 0.2 dB. A fit whose level the master gain
    /// cannot reach gives way to the other one when that is nearly as close (`levelMiss`).
    /// Depends on nothing but `base` and `user`: the same EQ always plays the same, live and from a slot.
    public static func tuned(base: StockCurve, user: [PEQBand], maxBands: Int = AirohaPEQ.maxBands) -> [PEQBand] {
        let target = targetDB(base: base, user: user)
        var starts: [[PEQBand]?] = [nil]
        var stock = Array(base.peakingEstimate.prefix(maxBands))
        if !stock.isEmpty {
            // Free bands start flat, spread over the octaves the stock stages leave out.
            var k = 0
            while stock.count < maxBands {
                stock.append(PEQBand(frequency: 30 * pow(600, Double(k % maxBands) / Double(maxBands - 1)), gain: 0, q: 1))
                k += 1
            }
            starts.append(stock)
        }
        let fits = starts.map { start in
            let bands = fit(target: target, bands: maxBands, start: start, iterations: start == nil ? 60 : 120)
            return (bands: bands, error: rmsError(bands, target: target))
        }
        let best = fits.min { $0.error < $1.error }!
        guard levelMiss(best.bands, targetDB: target) > 0.5 else { return best.bands }
        return fits.first { $0.error < best.error + 0.4 && levelMiss($0.bands, targetDB: target) <= 0.5 }?.bands ?? best.bands
    }

    /// How far (dB) `bands` stay from the level of `targetDB` with the best master gain the library allows.
    static func levelMiss(_ bands: [PEQBand], targetDB: [Double]) -> Double {
        abs(levelExcess(bands, targetDB: targetDB) + levelMatchedMaster(bands, targetDB: targetDB))
    }

    /// The user's `bands` with `added` ones on top, as at most `maxBands` bands: what "Describe a change" stores. While
    /// there is room the new bands are simply appended. In a full EQ, a new band at a place that already has one with
    /// the same width adds to it, bands that do nothing make room, and otherwise the summed curve is fitted again.
    public static func adding(_ added: [PEQBand], to bands: [PEQBand], maxBands: Int = AirohaPEQ.maxBands) -> [PEQBand] {
        if bands.count + added.count <= maxBands { return bands + added }
        var all = bands
        for b in added {
            if let i = all.firstIndex(where: {
                $0.isPlainPeaking && $0.frequency == b.frequency && $0.q == b.q && AirohaPEQ.gainRange.contains($0.gain + b.gain)
            }) {
                all[i].gain += b.gain
            } else {
                all.append(b)
            }
        }
        if all.count > maxBands { all.removeAll { !$0.enabled || $0.gain == 0 } }
        guard all.count > maxBands else { return all }
        let target = targetDB(base: nil, user: all)
        // Start from the user's own bands, so the result stays close to what they know: each start leaves out one of
        // the weakest bands.
        let weakest = all.indices.sorted { abs(all[$0].gain) < abs(all[$1].gain) }
        let extra = all.count - maxBands
        return (0..<min(4, all.count - extra + 1)).map { shift in
            let out = Set(weakest[shift..<(shift + extra)])
            let start = all.indices.filter { !out.contains($0) }.map { all[$0] }
            return fit(target: target, bands: maxBands, start: start, iterations: 60)
        }
        .min { rmsError($0, target: target) < rmsError($1, target: target) }!
    }

    /// Absolute target level in dB on `grid`: factory tuning (incl. its master gain) plus the user's bands.
    /// Without a base the user's bands alone, around 0 dB.
    public static func targetDB(base: StockCurve?, user: [PEQBand]) -> [Double] {
        let userDB = AirohaPEQ.responseDB(user, at: grid)
        guard let base else { return userDB }
        return zip(base.responseDB(at: grid), userDB).map(+)
    }

    /// Master gain (dB, within `AirohaPEQ.masterRange`) that makes `bands` play at the level of `targetDB`.
    /// The fit ignores the overall level and the Airoha library picks its own (about +2 dB), while the factory
    /// presets sit at −4…0 dB, so without this a custom EQ sounds louder than its base. The library maps a
    /// master gain ≤ 0 linearly, so one measurement at 0 dB is enough. Raising the level above the library's own
    /// choice is not possible (master gain ≤ 0).
    public static func levelMatchedMaster(_ bands: [PEQBand], targetDB: [Double]) -> Double {
        let master = (-levelExcess(bands, targetDB: targetDB) * 100).rounded() / 100
        return min(AirohaPEQ.masterRange.upperBound, max(AirohaPEQ.masterRange.lowerBound, master))
    }

    /// How much louder (dB) than `targetDB` the bands play at a master gain of 0 dB.
    private static func levelExcess(_ bands: [PEQBand], targetDB: [Double]) -> Double {
        guard targetDB.count == grid.count, let payload = try? AirohaPEQ.realtimePayload(bands, masterGain: 0),
              let sent = StockCurve(nvkeyValue: Array(payload.dropFirst())) else { return 0 }
        // Compare where the ear is most sensitive to level: 100 Hz … 10 kHz.
        let diffs = zip(grid, zip(sent.responseDB(at: grid), targetDB)).compactMap { f, pair in
            (100...10000).contains(f) ? pair.0 - pair.1 : nil
        }
        return diffs.reduce(0, +) / Double(max(diffs.count, 1))
    }

    /// Best fit of `target` (dB on `grid`, any constant offset ignored) with `bands` peaking filters.
    public static func fit(target: [Double], bands n: Int, start: [PEQBand]? = nil, iterations: Int = 60) -> [PEQBand] {
        precondition(target.count == grid.count)
        let weights = grid.map { $0 > 16000 ? 0.3 : 1.0 }
        // Parameters: per band log10(f), gain, log10(Q); last: constant offset.
        var p: [Double] = []
        if let start, start.count == n {
            for b in start { p += [log10(b.frequency), b.gain, log10(b.q)] }
        } else {
            for k in 0..<n { p += [log10(30 * pow(600, Double(k) / Double(max(n - 1, 1)))), 0, 0] }
        }
        p.append(target.reduce(0, +) / Double(target.count))
        p = clamp(p)

        let k = grid.count
        var perBand = (0..<n).map { bandDB(p, $0) }
        func residualOf(_ perBand: [[Double]], _ offset: Double) -> [Double] {
            (0..<k).map { f in (perBand.reduce(offset) { $0 + $1[f] } - target[f]) * weights[f] }
        }
        var r = residualOf(perBand, p[p.count - 1])
        var err = r.reduce(0) { $0 + $1 * $1 }
        var lambda = 1e-2
        let m = p.count
        for _ in 0..<iterations {
            // Jacobian: a band parameter only changes that band's curve; the offset shifts everything.
            var jac = [[Double]](repeating: [], count: m)
            for j in 0..<(m - 1) {
                var q = p
                q[j] += 1e-4
                let band = j / 3
                let changed = bandDB(q, band)
                jac[j] = (0..<k).map { (changed[$0] - perBand[band][$0]) / 1e-4 * weights[$0] }
            }
            jac[m - 1] = weights
            var jtj = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
            var jtr = [Double](repeating: 0, count: m)
            for a in 0..<m {
                for b in a..<m {
                    var s = 0.0
                    for f in 0..<k { s += jac[a][f] * jac[b][f] }
                    jtj[a][b] = s
                    jtj[b][a] = s
                }
                var s = 0.0
                for f in 0..<k { s += jac[a][f] * r[f] }
                jtr[a] = s
            }
            var improved = false
            while lambda < 1e8 {
                var a = jtj
                for i in 0..<m { a[i][i] *= 1 + lambda }
                let step = solve(a, jtr.map { -$0 })
                let q = clamp(zip(p, step).map(+))
                let qBands = (0..<n).map { bandDB(q, $0) }
                let rq = residualOf(qBands, q[m - 1])
                let eq = rq.reduce(0) { $0 + $1 * $1 }
                if eq < err {
                    let gain = (err - eq) / max(err, 1e-12)
                    (p, perBand, r, err, lambda) = (q, qBands, rq, eq, lambda / 3)
                    improved = gain > 1e-5
                    break
                }
                lambda *= 4
            }
            if !improved || err < 1e-6 { break }
        }
        return (0..<n).map { i in
            PEQBand(frequency: (pow(10, p[3 * i]) * 10).rounded() / 10,
                    gain: (p[3 * i + 1] * 100).rounded() / 100,
                    q: (pow(10, p[3 * i + 2]) * 1000).rounded() / 1000).clamped
        }
    }

    /// Root-mean-square deviation in dB between a fit and its target (constant offset removed).
    public static func rmsError(_ bands: [PEQBand], target: [Double]) -> Double {
        let model = AirohaPEQ.responseDB(bands, at: grid)
        let diff = zip(model, target).map { $0 - $1 }
        let mean = diff.reduce(0, +) / Double(diff.count)
        return sqrt(diff.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(diff.count))
    }

    // MARK: - Internals

    private static func clamp(_ p: [Double]) -> [Double] {
        var p = p
        let n = (p.count - 1) / 3
        let (fLo, fHi) = (log10(AirohaPEQ.frequencyRange.lowerBound), log10(AirohaPEQ.frequencyRange.upperBound))
        let (qLo, qHi) = (log10(AirohaPEQ.qRange.lowerBound), log10(AirohaPEQ.qRange.upperBound))
        for i in 0..<n {
            p[3 * i] = min(max(p[3 * i], fLo), fHi)
            p[3 * i + 1] = min(max(p[3 * i + 1], AirohaPEQ.gainRange.lowerBound), AirohaPEQ.gainRange.upperBound)
            p[3 * i + 2] = min(max(p[3 * i + 2], qLo), qHi)
        }
        return p
    }

    private static let trig: [(c1: Double, s1: Double, c2: Double, s2: Double)] = grid.map {
        let w = 2 * Double.pi * $0 / 48000
        return (cos(w), sin(w), cos(2 * w), sin(2 * w))
    }

    /// dB response on `grid` of band `i` in parameter vector `p` (RBJ peaking, 48 kHz).
    private static func bandDB(_ p: [Double], _ i: Int) -> [Double] {
        let f0 = pow(10, p[3 * i]), g = p[3 * i + 1], q = pow(10, p[3 * i + 2])
        let a = pow(10, g / 40)
        let w0 = 2 * Double.pi * f0 / 48000
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let (b0, b2, a0, a2) = (1 + alpha * a, 1 - alpha * a, 1 + alpha / a, 1 - alpha / a)
        return trig.map { t in
            let nr = b0 - 2 * c * t.c1 + b2 * t.c2, ni = 2 * c * t.s1 - b2 * t.s2
            let dr = a0 - 2 * c * t.c1 + a2 * t.c2, di = 2 * c * t.s1 - a2 * t.s2
            return 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
        }
    }

    /// Gaussian elimination with partial pivoting.
    private static func solve(_ a: [[Double]], _ b: [Double]) -> [Double] {
        let n = b.count
        var m = a
        var v = b
        for c in 0..<n {
            let piv = (c..<n).max { abs(m[$0][c]) < abs(m[$1][c]) } ?? c
            m.swapAt(c, piv)
            v.swapAt(c, piv)
            guard abs(m[c][c]) > 1e-12 else { continue }
            for r in (c + 1)..<n where m[r][c] != 0 {
                let f = m[r][c] / m[c][c]
                for k in c..<n { m[r][k] -= f * m[c][k] }
                v[r] -= f * v[c]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            guard abs(m[i][i]) > 1e-12 else { continue }
            var s = v[i]
            for k in (i + 1)..<n { s -= m[i][k] * x[k] }
            x[i] = s / m[i][i]
        }
        return x
    }
}
