import Foundation

/// How close an EQ sounds to the user's own sound (the "Find My Sound" result), for "Best match" in the gallery.
/// Compares what is heard: the factory tuning plus the EQ's bands, as a shape only (level does not count, the
/// app matches loudness anyway). Android mirror: `SoundMatch.kt`; fixtures: `shared/fixtures/sound-match.json`.
public enum SoundMatch {
    /// 40 points from 30 Hz to 16 kHz, evenly spaced on a log scale: where earbud EQs act and ears tell apart.
    public static let frequencies: [Double] = (0..<40).map { 30 * pow(16000.0 / 30, Double($0) / 39) }
    /// Up to this distance (dB) two curves count as a match: about the difference of one tone step of 2–3 dB.
    public static let close = 1.5

    /// Root mean square of the difference after removing each curve's mean, in dB. 0 = the same shape.
    public static func distance(_ a: [Double], _ b: [Double]) -> Double {
        precondition(a.count == b.count && !a.isEmpty)
        let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
        let sum = zip(a, b).reduce(0) { s, p in let d = (p.0 - ma) - (p.1 - mb); return s + d * d }
        return (sum / Double(a.count)).squareRoot()
    }

    /// An EQ as heard: its bands on top of its factory tuning (nil base = the bands alone).
    public struct Sound: Sendable {
        public var bands: [PEQBand]
        public var base: EQPreset?
        public init(bands: [PEQBand], base: EQPreset?) {
            self.bands = bands
            self.base = base
        }
    }

    /// Distance between two EQs as heard. When a factory tuning is not known (buds never read), only EQs on the same
    /// base can be compared, by their bands; otherwise nil.
    public static func distance(_ a: Sound, _ b: Sound, stock: [EQPreset: StockCurve]) -> Double? {
        func heard(_ s: Sound) -> [Double]? {
            let own = AirohaPEQ.responseDB(s.bands, at: frequencies)
            guard let base = s.base else { return own }
            guard let curve = stock[base] else { return nil }
            return zip(own, curve.responseDB(at: frequencies)).map(+)
        }
        if let ha = heard(a), let hb = heard(b) { return distance(ha, hb) }
        guard a.base == b.base else { return nil }
        return distance(AirohaPEQ.responseDB(a.bands, at: frequencies), AirohaPEQ.responseDB(b.bands, at: frequencies))
    }
}

extension PresetGallery {
    /// Entries ordered by distance (closest first); entries without one follow, newest first. Equal distances keep the
    /// gallery's order.
    public func ranked(by distances: [String: Double]) -> [Entry] {
        entries.enumerated().sorted { x, y in
            switch (distances[x.element.id], distances[y.element.id]) {
            case let (a?, b?) where a != b: a < b
            case (.some, nil): true
            case (nil, .some): false
            default: x.offset < y.offset
            }
        }.map(\.element)
    }
}
