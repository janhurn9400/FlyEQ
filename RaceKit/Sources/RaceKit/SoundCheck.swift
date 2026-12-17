// Test signals for the sound check: L/C/R balance chime, noise for ANC / transparency / seal checks,
// a 20 Hz–20 kHz sweep and single test tones. Nothing here talks to the earbuds.
//
// Ported from AirReps Studio, src/lib/audioBench.ts:
// Copyright (c) 2026 AirReps, MIT License (https://github.com/airpodsreplicas/airreps-studio).
// The noise generators, the volume taper and the sweep mapping match it sample for sample
// (shared/fixtures/sound-check.json). Studio renders through Web Audio; here every signal is rendered
// into a plain sample array, so the app only has to play buffers.

import Foundation

public enum SoundCheck {
    /// Hard ceiling on the linear output gain (about −9 dBFS): never loud or harsh.
    public static let safeMaxGain = 0.35
    public static let defaultVolume = 0.5
    public static let sweepMinHz = 20.0
    public static let sweepMaxHz = 20_000.0
    public static let sweepDuration = 12.0

    public enum Channel: String, CaseIterable, Sendable {
        case left, center, right

        /// Gains for (left, right). The centre plays on both sides at −3 dB each (equal power).
        public var gains: (left: Float, right: Float) {
            switch self {
            case .left: (1, 0)
            case .center: (Float(0.5.squareRoot()), Float(0.5.squareRoot()))
            case .right: (0, 1)
            }
        }
    }

    public enum Noise: String, CaseIterable, Sendable {
        /// Low brown noise with a hum around 95 Hz, like an aircraft cabin: what ANC should remove.
        case cabin
        /// Pink noise shaped around speech: what transparency should let through.
        case cafe
        /// Full-band noise: for ear-tip seal and left/right balance.
        case white
    }

    public struct Tone: Sendable, Hashable {
        public let hz: Double
        public init(hz: Double) { self.hz = hz }
    }

    /// Test tones from Studio's discrete presets.
    public static let tones: [Tone] = [40, 100, 1000, 4000, 10_000].map(Tone.init)

    // MARK: Level

    /// UI volume 0…1 → linear gain, with a perceptual taper and capped at `safeMaxGain`.
    public static func safeGain(volume: Double) -> Double {
        guard volume.isFinite, volume > 0 else { return 0 }
        return min(safeMaxGain, pow(min(1, volume), 1.8) * safeMaxGain)
    }

    /// Equal-loudness trim so 4 kHz isn't piercingly louder than 40 Hz.
    public static func toneTrim(hz: Double) -> Double {
        hz >= 2000 && hz <= 6000 ? 0.36 : hz >= 8000 ? 0.42 : 0.58
    }

    // MARK: Sweep

    /// Logarithmic sweep progress 0…1 → frequency.
    public static func sweepHz(progress: Double, minHz: Double = sweepMinHz, maxHz: Double = sweepMaxHz) -> Double {
        let lo = max(1, minHz), hi = max(lo, maxHz)
        let p = progress.isFinite ? min(1, max(0, progress)) : 0
        return lo * pow(hi / lo, p)
    }

    /// Inverse of `sweepHz`.
    public static func sweepProgress(hz: Double, minHz: Double = sweepMinHz, maxHz: Double = sweepMaxHz) -> Double {
        let lo = max(1, minHz), hi = max(lo, maxHz)
        guard hi != lo, hz.isFinite else { return 0 }
        return log(min(hi, max(lo, hz)) / lo) / log(hi / lo)
    }

    // MARK: Noise (bit-exact with Studio)

    /// Mulberry32, as in Studio, so the noise is reproducible across platforms.
    struct Mulberry32 {
        private var state: UInt32
        init(seed: UInt32) { state = seed }

        mutating func next() -> Double {
            state = state &+ 0x6D2B_79F5
            var t = (state ^ (state >> 15)) &* (1 | state)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
    }

    public static func whiteNoise(length: Int, seed: UInt32 = 0x51A7_C0DE) -> [Float] {
        var rng = Mulberry32(seed: seed)
        var out = [Float](repeating: 0, count: max(0, length))
        for i in out.indices { out[i] = Float(rng.next() * 2 - 1) }
        return finalize(out)
    }

    /// −3 dB/oct (Paul Kellet's filter).
    public static func pinkNoise(length: Int, seed: UInt32 = 0x9E37_79B9) -> [Float] {
        var rng = Mulberry32(seed: seed)
        var out = [Float](repeating: 0, count: max(0, length))
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0
        for i in out.indices {
            let white = rng.next() * 2 - 1
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.969 * b2 + white * 0.153852
            b3 = 0.8665 * b3 + white * 0.3104856
            b4 = 0.55 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.016898
            // Summed left to right in doubles, like JavaScript.
            var sum = b0 + b1
            sum += b2
            sum += b3
            sum += b4
            sum += b5
            sum += b6
            sum += white * 0.5362
            out[i] = Float(sum)
            b6 = white * 0.115926
        }
        return finalize(out)
    }

    /// −6 dB/oct (leaky integrator).
    public static func brownNoise(length: Int, seed: UInt32 = 0x243F_6A88) -> [Float] {
        var rng = Mulberry32(seed: seed)
        var out = [Float](repeating: 0, count: max(0, length))
        var last = 0.0
        for i in out.indices {
            let white = rng.next() * 2 - 1
            last = (last + 0.025 * white) / 1.025
            out[i] = Float(last)
        }
        return finalize(out)
    }

    /// Remove DC, normalise the peak to `maxPeak` and crossfade the tail into the start for a seamless loop.
    /// Values are stored as Float after every step, like Studio's Float32Array.
    static func finalize(_ input: [Float], maxPeak: Double = 0.85) -> [Float] {
        var s = input
        let n = s.count
        guard n > 0 else { return s }
        var sum = 0.0
        for v in s { sum += Double(v) }
        let mean = sum / Double(n)
        var peak = 0.0
        for i in 0..<n {
            let v = Double(s[i]) - mean
            s[i] = Float(v)
            peak = max(peak, abs(v))
        }
        let scale = peak > 1e-6 ? maxPeak / peak : 0
        for i in 0..<n { s[i] = Float(Double(s[i]) * scale) }
        let fade = min(2048, Int(Double(n) * 0.02))
        if fade > 16 {
            for i in 0..<fade {
                let t = Double(i) / Double(fade)
                let tail = n - fade + i
                s[tail] = Float(Double(s[tail]) * (1 - t) + Double(s[i]) * t)
            }
        }
        return s
    }

    // MARK: Rendered signals

    /// Seeds Studio uses per profile and side, so left and right are decorrelated.
    static func seeds(_ noise: Noise) -> (left: UInt32, right: UInt32) {
        switch noise {
        case .cabin: (0x101, 0x102)
        case .cafe: (0x201, 0x202)
        case .white: (0x301, 0x302)
        }
    }

    /// A 4 s stereo noise loop with the profile's filters and level.
    public static func noiseLoop(_ noise: Noise, sampleRate: Double, seconds: Double = 4) -> (left: [Float], right: [Float]) {
        let length = max(1024, Int(sampleRate * seconds))
        let seeds = seeds(noise)
        let raw: (Int, UInt32) -> [Float] = switch noise {
        case .cabin: { brownNoise(length: $0, seed: $1) }
        case .cafe: { pinkNoise(length: $0, seed: $1) }
        case .white: { whiteNoise(length: $0, seed: $1) }
        }
        let level: Float = switch noise {
        case .cabin: 0.92
        case .cafe: 0.65
        case .white: 0.42
        }
        func shaped(_ x: [Float]) -> [Float] {
            var y = x
            for filter in filters(noise, sampleRate: sampleRate) { filter.process(&y) }
            return y.map { $0 * level }
        }
        return (shaped(raw(length, seeds.left)), shaped(raw(length, seeds.right)))
    }

    static func filters(_ noise: Noise, sampleRate: Double) -> [Biquad] {
        switch noise {
        case .cabin: [.highpass(34, qDB: 0.7, rate: sampleRate), .lowpass(260, qDB: 0.75, rate: sampleRate),
                      .peaking(95, q: 1.8, gainDB: 4.5, rate: sampleRate)]
        case .cafe: [.highpass(140, qDB: 1, rate: sampleRate), .peaking(850, q: 0.9, gainDB: 3, rate: sampleRate),
                     .lowpass(5500, qDB: 0.7, rate: sampleRate)]
        case .white: [.lowpass(min(16_500, sampleRate * 0.45), qDB: 0.7, rate: sampleRate)]
        }
    }

    /// The balance chime (A4 → E5 with an octave shimmer and a 110 Hz body), mono, about 0.8 s.
    public static func chime(sampleRate: Double) -> [Float] {
        struct Partial { let hz, gain, delay, duration: Double; let triangle: Bool }
        let partials = [
            Partial(hz: 110, gain: 0.22, delay: 0, duration: 0.26, triangle: false),
            Partial(hz: 440, gain: 0.42, delay: 0, duration: 0.55, triangle: false),
            Partial(hz: 880, gain: 0.14, delay: 0, duration: 0.42, triangle: true),
            Partial(hz: 659.25, gain: 0.36, delay: 0.14, duration: 0.62, triangle: false),
            Partial(hz: 1318.5, gain: 0.1, delay: 0.14, duration: 0.46, triangle: false),
        ]
        let total = 0.82
        var out = [Float](repeating: 0, count: Int(total * sampleRate))
        for i in out.indices {
            let t = Double(i) / sampleRate
            // Overall envelope: 15 ms attack, exponential decay to −62 dB at 0.78 s.
            let env = t < 0.015 ? t / 0.015 : expDecay(from: 1, to: 0.0008, over: 0.78 - 0.015, at: t - 0.015)
            var v = 0.0
            for p in partials where t >= p.delay && t < p.delay + p.duration {
                let local = t - p.delay
                let g = local < 0.012 ? p.gain * local / 0.012
                    : expDecay(from: p.gain, to: 0.0005, over: p.duration - 0.012, at: local - 0.012)
                let phase = 2 * Double.pi * p.hz * local
                v += g * (p.triangle ? triangle(phase) : sin(phase))
            }
            out[i] = Float(v * env)
        }
        return out
    }

    /// One second of a sine at `hz` (a whole number of cycles, so it loops without a click), trimmed per frequency.
    public static func toneLoop(hz: Double, sampleRate: Double) -> [Float] {
        let f = max(sweepMinHz, min(sweepMaxHz, hz))
        let cycles = max(1, (f * 1).rounded())
        let length = Int(sampleRate)
        let trim = toneTrim(hz: f)
        return (0..<length).map { Float(trim * sin(2 * Double.pi * cycles * Double($0) / Double(length))) }
    }

    /// The whole logarithmic sweep, with 30 ms / 50 ms edges.
    public static func sweep(sampleRate: Double, duration: Double = sweepDuration) -> [Float] {
        let n = Int(duration * sampleRate)
        let k = log(sweepMaxHz / sweepMinHz)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            // Phase of an exponential chirp: f(t) = f0 * e^(k t / T).
            let phase = 2 * Double.pi * sweepMinHz * duration / k * (exp(k * t / duration) - 1)
            let edge = min(t / 0.03, (duration - t) / 0.05, 1)
            out[i] = Float(0.55 * max(0, edge) * sin(phase))
        }
        return out
    }

    private static func expDecay(from a: Double, to b: Double, over d: Double, at t: Double) -> Double {
        guard d > 0 else { return b }
        return a * pow(b / a, min(1, max(0, t / d)))
    }

    private static func triangle(_ phase: Double) -> Double {
        let x = phase / (2 * Double.pi)
        return 4 * abs(x - (x + 0.5).rounded(.down)) - 1
    }
}

/// RBJ biquad with Web Audio's parameter conventions (lowpass/highpass Q in dB).
struct Biquad {
    let b0, b1, b2, a1, a2: Double

    static func lowpass(_ f: Double, qDB: Double, rate: Double) -> Biquad {
        let w = 2 * Double.pi * f / rate, alpha = sin(w) / (2 * pow(10, qDB / 20)), c = cos(w)
        return normalized(b0: (1 - c) / 2, b1: 1 - c, b2: (1 - c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    static func highpass(_ f: Double, qDB: Double, rate: Double) -> Biquad {
        let w = 2 * Double.pi * f / rate, alpha = sin(w) / (2 * pow(10, qDB / 20)), c = cos(w)
        return normalized(b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    static func peaking(_ f: Double, q: Double, gainDB: Double, rate: Double) -> Biquad {
        let w = 2 * Double.pi * f / rate, alpha = sin(w) / (2 * q), c = cos(w), A = pow(10, gainDB / 40)
        return normalized(b0: 1 + alpha * A, b1: -2 * c, b2: 1 - alpha * A, a0: 1 + alpha / A, a1: -2 * c, a2: 1 - alpha / A)
    }

    private static func normalized(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) -> Biquad {
        Biquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    /// Filters in place (direct form I). Runs over the buffer twice and keeps the second pass, so the loop
    /// point starts with the filter already settled.
    func process(_ x: inout [Float]) {
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var out = x
        for _ in 0..<2 {
            for i in x.indices {
                let xi = Double(x[i])
                let y = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = xi; y2 = y1; y1 = y
                out[i] = Float(y)
            }
        }
        x = out
    }
}
