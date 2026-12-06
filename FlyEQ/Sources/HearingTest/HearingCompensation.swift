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

    /// Ten band gains (0…12 dB).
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

extension CustomEQStore {
    private static let hearingKey = "hearingCompensation.v1"

    var hearing: HearingCompensation? {
        get { defaults.data(forKey: Self.hearingKey).flatMap { try? JSONDecoder().decode(HearingCompensation.self, from: $0) } }
        nonmutating set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.hearingKey)
            } else {
                defaults.removeObject(forKey: Self.hearingKey)
            }
        }
    }
}
