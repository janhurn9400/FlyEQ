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
    /// Normal hearing threshold in dB SPL at `frequencies`: the mean of the free-field curve (ISO 389-7: open ear,
    /// with the ear canal's 3–4 kHz resonance) and the insert-earphone curve (ISO 389-2 in an occluded-ear simulator,
    /// IEC 60318-4, as listed for ER-3A / IP30: deep foam tip, no resonance). Earbuds sit in between: they seal the
    /// canal, but shallower than a foam tip. No standard covers them, so this is an estimate. The free-field curve
    /// alone boosted treble for normal ears, the insert curve alone took all of it away.
    public static let reference: [Double] = [14.45, 6.95, 3.95, 5.1, 3.6, 4.8, 10.15, 14.05]

    /// The ten graphic EQ bands the result is built from (same as the app's 10-band EQ).
    public static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let bandQ = 1.4
    /// Most boost per band. Static EQ applies at every level, so loud passages get it too; hearing aid fittings
    /// give little gain for mild losses, and the one earbud app found to compute its compensation as a static EQ
    /// (SoundPeats adaptive EQ, read 2026-12-07) stops at +6 dB.
    public static let maxBoost = 6.0
    /// Most boost at the low pitches (250 and 500 Hz bands). In-ear thresholds there mostly measure the seal and
    /// masking (body noise under a sealed tip, noise-cancelling hiss), not hearing.
    public static let lowBoostLimit = 3.0
    /// Combined loss at 250/500 Hz from which the result mentions the limit (heard clearly worse there).
    public static let lowLossNote = 10.0
    /// Loss in dB that counts as normal and is not compensated: the step size of the test and the scatter between
    /// two runs are of that order. Without it measurement noise only ever turns into boost.
    public static let normalRange = 5.0
    /// Default share of the remaining loss that is compensated. Well below the half-gain rule of hearing aids: the
    /// EQ is static (no compression), so it also lifts loud sounds. About what SoundPeats' static adaptive EQ gives
    /// (+6 dB for a threshold 35 dB above its normal).
    public static let defaultStrength = 0.2

    /// Loss per test frequency in dB relative to the best-hearing frequencies (0 = as good as the best), from the
    /// thresholds of one ear in dBFS. Normalised by the mean of the two best frequencies from 1 kHz up, so one lucky
    /// tap does not shift everything. The low pitches do not set the reference: in-ear thresholds there depend on
    /// the seal and the earbuds' bass, and a good value there would raise every other band (a bass cut in effect).
    public static func relativeLoss(_ thresholds: [Double]) -> [Double] {
        precondition(thresholds.count == frequencies.count)
        let rel = zip(thresholds, reference).map { $0 - $1 }
        let best = rel[referenceRange].sorted().prefix(2)
        let floor = best.reduce(0, +) / Double(best.count)
        return rel.map { max(0, $0 - floor) }
    }

    /// Test frequencies that set the reference level (1–8 kHz).
    public static let referenceRange = 2..<8

    /// The measured threshold of the test frequency closest to `index` (in octaves), as a starting point for the
    /// search there; nil when nothing is measured yet.
    public static func nearestMeasured(_ index: Int, in values: [Double?]) -> Double? {
        values.indices.filter { values[$0] != nil && $0 != index }
            .min { abs(log2(frequencies[$0] / frequencies[index])) < abs(log2(frequencies[$1] / frequencies[index])) }
            .flatMap { values[$0] }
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

    /// Target boost at each of the ten bands: the loss beyond `normalRange` within the band's octave times `strength`; below 250 Hz (not
    /// tested) the 250 Hz value carries on, so the bass is not cut once the level is matched; at most
    /// `lowBoostLimit` up to 500 Hz (the seal of the earbud dominates there), half of 8 kHz at 16 kHz (not tested).
    public static func target(loss: [Double], strength: Double) -> [Double] {
        precondition(loss.count == frequencies.count)
        let s = min(max(strength, 0), 1)
        func octave(_ f: Double) -> Double {
            let inside = frequencies.indices.filter { frequencies[$0] >= f / 2.squareRoot() && frequencies[$0] < f * 2.squareRoot() }
            return inside.map { max(0, loss[$0] - normalRange) }.reduce(0, +) / Double(max(inside.count, 1))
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

/// One threshold search, ascending method as in audiometry: every run starts below the threshold and gets louder
/// until the user taps. A coarse run in 5 dB steps finds the region, a fine run in 2.5 dB steps from 7.5 dB below
/// it measures it again. Each run counts the middle between the level heard and the step before (the threshold
/// lies in between). Two runs that agree within `agreement` are averaged; otherwise a third fine run decides
/// (median of three).
///
/// Rules that keep a run honest:
/// - A tap at the first tone of a run does not count (the run did not start below the threshold): it starts again
///   10 dB lower.
/// - With `catchTrial`, one step of the coarse run is silent; a tap there counts as a false tap and restarts the run
///   10 dB lower.
/// - Without an estimate an uncounted orientation run in 10 dB steps comes first; the coarse run starts 15 dB below
///   its tap.
/// - A coarse run past `ceiling` ends the search: not heard (threshold `ceiling + step`).
public struct HearingSearch: Sendable {
    /// Where a search without an estimate starts (inaudible at the test volume for normal hearing). Also the floor.
    public static let start = -90.0
    public static let step = 5.0
    public static let fineStep = 2.5
    /// Loudest test tone. Beyond it the frequency counts as not heard (threshold `ceiling + step`).
    public static let ceiling = -20.0
    /// Step of the orientation run (`orient`): coarse, to find the region fast.
    public static let orientStep = 10.0
    /// How far below an estimate (the nearest measured frequency) a search starts: two silent steps.
    public static let belowEstimate = 10.0
    /// How far below the coarse result a fine run starts.
    public static let fineBelow = 7.5
    /// Two runs further apart than this (dB) need a third.
    public static let agreement = 7.5
    /// How much lower a run starts again after a false tap or a tap at its first tone.
    public static let restartBelow = 10.0

    public struct Step: Equatable, Sendable {
        /// Level in dBFS; nil for a silent catch step.
        public let level: Double?
    }

    enum Run: Sendable { case orient, coarse, fine }

    /// The result of each counted run in dBFS.
    public private(set) var runs: [Double] = []
    private var finished = false
    private var level: Double
    private var run: Run
    /// The run is at its first tone.
    private var firstTone = true
    private var silentLeft = 0
    /// The silent catch step is still to come.
    private var catchPending: Bool
    public private(set) var falseTaps = 0

    /// `catchTrial`: whether one step of the coarse run is silent. `startLevel`: where the search starts.
    /// `orient`: begin with an uncounted run in 10 dB steps (no estimate known yet).
    public init(catchTrial: Bool, startLevel: Double = HearingSearch.start, orient: Bool = false) {
        catchPending = catchTrial
        run = orient ? .orient : .coarse
        level = min(max(startLevel, Self.start), Self.ceiling)
    }

    /// Start level for a frequency whose nearest measured threshold is `estimate` (nil = unknown).
    public static func startLevel(estimate: Double?) -> Double {
        guard let estimate else { return start }
        return min(max(estimate - belowEstimate, start), ceiling)
    }

    /// The step to play now, or nil when the threshold is known.
    public var current: Step? {
        guard !finished else { return nil }
        return silentLeft > 0 ? Step(level: nil) : Step(level: level)
    }

    /// Threshold in dBFS once the search is done: mean of two runs, median of three.
    public var threshold: Double? {
        guard finished else { return nil }
        if runs.count == 3 { return runs.sorted()[1] }
        return runs.reduce(0, +) / Double(runs.count)
    }

    /// True when the frequency was not heard even at the loudest level.
    public var notHeard: Bool { (threshold ?? -.infinity) > Self.ceiling }

    private var stepSize: Double {
        switch run {
        case .orient: Self.orientStep
        case .coarse: Self.step
        case .fine: Self.fineStep
        }
    }

    private mutating func restart(at newLevel: Double) {
        level = max(Self.start, newLevel)
        firstTone = true
        silentLeft = 0
    }

    /// The user tapped "heard it" during the current step.
    public mutating func tap() {
        guard let step = current else { return }
        if step.level == nil {
            // Tapped at silence.
            falseTaps += 1
            restart(at: level - Self.restartBelow)
            return
        }
        if firstTone, level > Self.start {
            // Heard right away: the run did not start below the threshold.
            restart(at: level - Self.restartBelow)
            return
        }
        switch run {
        case .orient:
            run = .coarse
            restart(at: level - 15)
        case .coarse:
            runs.append(result(level))
            run = .fine
            restart(at: level - Self.fineBelow)
        case .fine:
            endFineRun(result(level))
        }
    }

    /// The current step ended without a tap.
    public mutating func timeout() {
        guard let step = current else { return }
        if step.level == nil { silentLeft -= 1; return }
        firstTone = false
        level += stepSize
        if level > Self.ceiling {
            if run == .fine {
                // Heard in the coarse run, not in this one up to the loudest tone.
                endFineRun(Self.ceiling + Self.step)
            } else {
                runs = [Self.ceiling + Self.step]
                finished = true
            }
            return
        }
        if run == .coarse, catchPending {
            catchPending = false
            silentLeft = 1
        }
    }

    /// Two runs that agree are enough; otherwise a third one starts below both.
    private mutating func endFineRun(_ value: Double) {
        runs.append(value)
        if runs.count == 3 || abs(runs[0] - runs[1]) <= Self.agreement {
            finished = true
        } else {
            restart(at: min(runs[0], runs[1]) - Self.fineBelow)
        }
    }

    /// A run's result: the threshold lies between the level heard and the step before; at the floor, the floor.
    private func result(_ heard: Double) -> Double {
        heard <= Self.start ? heard : heard - stepSize / 2
    }
}
