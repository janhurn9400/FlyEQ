import Foundation
import RaceKit

/// The result of the hearing test: a boost for the pitches heard less well, laid on top of whatever EQ plays
/// (factory preset or own EQ), so the user keeps the sound they like. Sent live through `0x0E03`; an EQ saved to a
/// slot while it is on has it baked in (`CustomEQ.slotHearing`), a slot written with another state counts as
/// outdated and plays live until it is updated. Personal: never in shared presets.
struct HearingCompensation: Codable, Equatable {
    /// Quietest level heard per test frequency (`HearingProfile.frequencies`), dBFS.
    var left: [Double]
    var right: [Double]
    /// Test frequencies not heard even at the loudest tone.
    var notHeard: [Double] = []
    var strength = HearingProfile.defaultStrength
    var enabled = true
    var date = Date()
    /// The 1 kHz retest differed by more than 10 dB from the first measurement: the result is uncertain.
    var inconsistent: Bool?
    /// Version of the compensation math the strength was chosen with: nil = before 2026-12-06 (default 50 %),
    /// 2 = 2026-12-06 (default 30 %), 3 = from 2026-12-07 (default 20 %).
    var math: Int? = Self.currentMath
    static let currentMath = 3
    /// Default strength of each older math version.
    private static func oldDefault(_ math: Int?) -> Double? {
        switch math {
        case nil: 0.5
        case 2: 0.3
        default: nil
        }
    }

    /// A result stored with an older math: its old default strength becomes the new one (a strength the user picked
    /// stays). The thresholds are kept, so the gains follow the new math without a new test.
    func migrated() -> HearingCompensation {
        guard math != Self.currentMath else { return self }
        var h = self
        if let old = Self.oldDefault(math), abs(h.strength - old) < 0.001 { h.strength = HearingProfile.defaultStrength }
        h.math = Self.currentMath
        return h
    }

    /// Ten band gains (0…`HearingProfile.maxBoost` dB).
    var gains: [Double] { HearingProfile.gains(left: left, right: right, strength: strength) }

    /// The bands added to the curve (zero bands left out).
    var bands: [PEQBand] { GraphicEQ.bands(gains).filter { $0.gain != 0 } }

    /// Largest loss at 250/500 Hz when the low pitches were heard clearly worse (their boost stays limited).
    var lowLoss: Double? { HearingProfile.lowLoss(left: left, right: right) }

    /// Left minus right in dB, when the difference is worth a balance setting (3 dB or more).
    var balanceHint: Double? {
        let b = HearingProfile.balance(left: left, right: right)
        return abs(b) >= 3 ? b : nil
    }
}

extension HearingCompensation {
    /// As it travels with "Transfer to another device" (`PresetLibrary.Tuning`).
    var transferTuning: PresetLibrary.Tuning {
        PresetLibrary.Tuning(left: left, right: right, notHeard: notHeard, strength: strength, enabled: enabled)
    }

    /// Taken over from another device: same thresholds, strength and switch; today's date.
    init(transfer t: PresetLibrary.Tuning) {
        self.init(left: t.left, right: t.right, notHeard: t.notHeard, strength: t.strength, enabled: t.enabled)
    }
}

extension CustomEQStore {
    private static let hearingKey = "hearingCompensation.v1"

    var hearing: HearingCompensation? {
        get { defaults.data(forKey: Self.hearingKey).flatMap { try? JSONDecoder().decode(HearingCompensation.self, from: $0) }?.migrated() }
        nonmutating set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.hearingKey)
            } else {
                defaults.removeObject(forKey: Self.hearingKey)
            }
        }
    }
}
