import Foundation

/// Hearing test → EQ. Pure math, mirrored in `android/race` (`HearingProfile.kt`) and checked by both against
/// `shared/fixtures/hearing-profile.json`.
///
/// The earbuds are not calibrated, so the test cannot measure absolute hearing levels. It measures the quietest
/// level heard per frequency (in dBFS, at a fixed system volume) and compares the *shape* with normal hearing:
/// frequencies heard worse than the others get boosted. Not a medical test.
public enum HearingProfile {
    /// Test frequencies in Hz (audiometric, 250 Hz–8 kHz).
    public static let frequencies: [Double] = [250, 500, 1000, 2000, 3000, 4000, 6000, 8000]
    /// Order the test plays them in: 1 kHz first (easy to hear, gets the user used to the task).
    public static let order: [Int] = [2, 3, 4, 5, 6, 7, 1, 0]
    /// Normal hearing threshold in dB SPL at `frequencies` (ISO 389-7, free field): ears are less sensitive in the
    /// bass and at 8 kHz, so equal measured levels there do not mean a loss.
    public static let reference: [Double] = [11.4, 4.4, 2.4, -1.3, -5.8, -5.4, 4.3, 12.6]

    /// The ten graphic EQ bands the result is built from (same as the app's 10-band EQ).
    public static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let bandQ = 1.4
    public static let maxBoost = 12.0
    /// Most boost at the low pitches (250 and 500 Hz bands). In-ear thresholds there mostly measure the seal and
    /// masking (body noise under a sealed tip, noise-cancelling hiss), not hearing.
    public static let lowBoostLimit = 3.0
    /// Combined loss at 250/500 Hz from which the result mentions the limit (heard clearly worse there).
    public static let lowLossNote = 10.0
    /// Default share of the measured loss that is compensated (hearing aid fittings use about half).
    public static let defaultStrength = 0.5

    /// Loss per test frequency in dB relative to the best-hearing frequencies (0 = as good as the best), from the
    /// thresholds of one ear in dBFS. Normalised by the mean of the two best frequencies, so one lucky tap does
    /// not shift everything.
    public static func relativeLoss(_ thresholds: [Double]) -> [Double] {
        precondition(thresholds.count == frequencies.count)
        let rel = zip(thresholds, reference).map { $0 - $1 }
        let best = rel.sorted().prefix(2)
        let floor = best.reduce(0, +) / Double(best.count)
        return rel.map { max(0, $0 - floor) }
    }

    /// Loss of both ears per test frequency (mean of left and right): the buds play one curve for both ears.
    public static func combinedLoss(left: [Double], right: [Double]) -> [Double] {
        zip(relativeLoss(left), relativeLoss(right)).map { ($0 + $1) / 2 }
    }

    /// The low pitches (250 and 500 Hz) were heard clearly worse than the best ones: the largest combined loss
    /// there in dB, or nil below `lowLossNote`. The boost there stays limited; this is only for the result note.
    public static func lowLoss(left: [Double], right: [Double]) -> Double? {
        let loss = combinedLoss(left: left, right: right)
        let worst = max(loss[0], loss[1])
        return worst >= lowLossNote ? worst : nil
    }

    /// How much more the left ear needs than the right, in dB (mean over 500 Hz–4 kHz; negative = right needs
    /// more). Measured with the raw thresholds, so an ear that is quieter overall shows up here.
    public static func balance(left: [Double], right: [Double]) -> Double {
        let mid = 1...5
        let diff = mid.map { left[$0] - right[$0] }
        return diff.reduce(0, +) / Double(diff.count)
    }

    /// Target boost at each of the ten bands: the loss within the band's octave times `strength`; below 250 Hz (not
    /// tested) the 250 Hz value carries on, so the bass is not cut once the level is matched; at most
    /// `lowBoostLimit` up to 500 Hz (the seal of the earbud dominates there), half of 8 kHz at 16 kHz (not tested).
    public static func target(loss: [Double], strength: Double) -> [Double] {
        precondition(loss.count == frequencies.count)
        let s = min(max(strength, 0), 1)
        func octave(_ f: Double) -> Double {
            let inside = frequencies.indices.filter { frequencies[$0] >= f / 2.squareRoot() && frequencies[$0] < f * 2.squareRoot() }
            return inside.map { loss[$0] }.reduce(0, +) / Double(max(inside.count, 1))
        }
        return bandFrequencies.map { f in
            let value: Double
            switch f {
            case ..<250: value = octave(250)
            case 16000: value = octave(8000) / 2
            default: value = octave(f)
            }
            return min(value * s, f <= 500 ? lowBoostLimit : maxBoost)
        }
    }

    /// Whole-dB gains for the ten bands whose summed response matches `target` (neighbouring octave bands overlap,
    /// so copying the target would overshoot).
    public static func gains(target: [Double]) -> [Double] {
        func bands(_ g: [Double]) -> [PEQBand] {
            zip(bandFrequencies, g).map { PEQBand(frequency: $0, gain: $1, q: bandQ) }
        }
        var g = target
        for _ in 0..<12 {
            let now = AirohaPEQ.responseDB(bands(g), at: bandFrequencies)
            g = zip(g, zip(target, now)).map { min(max($0 + 0.7 * ($1.0 - $1.1), -maxBoost), maxBoost) }
        }
        return g.map { min(max($0.rounded(), 0), maxBoost) }
    }

    /// The whole chain: thresholds of both ears (dBFS) → ten band gains.
    public static func gains(left: [Double], right: [Double], strength: Double = defaultStrength) -> [Double] {
        gains(target: target(loss: combinedLoss(left: left, right: right), strength: strength))
    }
}

/// One threshold search (ascending method): the tone starts a little below the expected threshold and gets louder
/// in 5 dB steps until the user taps; the level heard is the threshold. One tap per frequency keeps the test short;
/// the test runner checks reliability by measuring 1 kHz a second time. With `catchTrial`, one step after the first
/// counted step is silent: a tap there counts as a false tap and restarts the run 10 dB lower.
/// Without an estimate an uncounted orientation run in 10 dB steps comes first; the counted run starts 15 dB below
/// its tap.
public struct HearingSearch: Sendable {
    /// Where a search without an estimate starts (inaudible at the test volume for normal hearing).
    public static let start = -90.0
    public static let step = 5.0
    /// Loudest test tone. Beyond it the frequency counts as not heard (threshold `ceiling + step`).
    public static let ceiling = -20.0
    /// Step of the orientation run (`orient`): coarse, to find the region fast.
    public static let orientStep = 10.0
    /// How far below an estimate (the neighbouring frequency's threshold) a search starts: two silent steps.
    public static let belowEstimate = 10.0

    public struct Step: Equatable, Sendable {
        /// Level in dBFS; nil for a silent catch step.
        public let level: Double?
    }

    /// The level heard (one entry once done).
    public private(set) var heard: [Double] = []
    private var level: Double
    private var silentLeft = 0
    /// The silent catch step is still to come.
    private var catchPending: Bool
    /// The orientation run is going on: coarse steps, its tap only sets where the counted run starts.
    private var orienting: Bool
    public private(set) var falseTaps = 0

    /// `catchTrial`: whether one step of the counted run is silent. `startLevel`: where the search starts.
    /// `orient`: begin with an uncounted run in 10 dB steps (no estimate known yet).
    public init(catchTrial: Bool, startLevel: Double = HearingSearch.start, orient: Bool = false) {
        catchPending = catchTrial
        orienting = orient
        level = min(max(startLevel, Self.start), Self.ceiling)
    }

    /// Start level for a frequency whose neighbour's threshold is `estimate` (nil = unknown).
    public static func startLevel(estimate: Double?) -> Double {
        guard let estimate else { return start }
        return min(max(estimate - belowEstimate, start), ceiling)
    }

    /// The step to play now, or nil when the threshold is known.
    public var current: Step? {
        guard threshold == nil else { return nil }
        return silentLeft > 0 ? Step(level: nil) : Step(level: level)
    }

    /// Threshold in dBFS once the search is done.
    public var threshold: Double? { heard.first }

    /// True when the frequency was not heard even at the loudest level.
    public var notHeard: Bool { heard.contains { $0 > Self.ceiling } }

    /// The user tapped "heard it" during the current step.
    public mutating func tap() {
        guard let step = current else { return }
        if step.level == nil {
            // Tapped at silence: the run starts again a little lower.
            falseTaps += 1
            silentLeft = 0
            level = max(Self.start, level - 10)
            return
        }
        if orienting {
            // Only orientation: the counted run starts a little below.
            orienting = false
            level = max(Self.start, level - 15)
            return
        }
        heard = [level]
    }

    /// The current step ended without a tap.
    public mutating func timeout() {
        guard let step = current else { return }
        if step.level == nil { silentLeft -= 1; return }
        level += orienting ? Self.orientStep : Self.step
        if level > Self.ceiling {
            heard = [Self.ceiling + Self.step]
            return
        }
        if !orienting, catchPending {
            catchPending = false
            silentLeft = 1
        }
    }
}
