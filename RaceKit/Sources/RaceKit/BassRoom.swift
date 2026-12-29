import Foundation

/// "More bass" while Clean Bass is on. A lift right on the bass peak only makes Clean Bass turn everything down by the
/// same amount. So the wish first fills in next to the peak, where the curve is still lower, and raises the peak only
/// for what is left. The bass gets as much more energy against the rest as with the plain lift, only wider.
public struct BassRoom: Sendable {
    /// What plays below the user's bands (factory tuning, Personal Tuning), in dB on `PEQFit.grid`.
    let below: [Double]
    let limitDB: Double

    public init(base: StockCurve?, extra: [PEQBand], limitDB: Double) {
        below = PEQFit.targetDB(base: base, user: extra)
        self.limitDB = limitDB
    }

    /// Where the energy of the wish is compared.
    private static let heard: ClosedRange<Double> = 30...125
    /// Most a gap next to the peak is filled, so the curve keeps its shape.
    static let maxFill = 5.0
    private static let width = 1.4

    /// Bands that do the work of `lift` (a boost in the bass) on a curve that adds `user` dB; nil when the plain lift
    /// already is the best way. `bands`: the EQ's bands now. Where it has some next to the peak, those are moved instead
    /// of adding new ones: a full EQ keeps its bands and does not have to be fitted again.
    func fill(for lift: PEQBand, user: [Double], bands: [PEQBand] = []) -> [PEQBand]? {
        guard lift.gain > 0, user.count == below.count else { return nil }
        let places = PEQFit.grid.indices.filter { MusicHeadroom.bass.contains(PEQFit.grid[$0]) }
        let freqs = places.map { PEQFit.grid[$0] }
        let now = places.map { below[$0] + user[$0] }
        func response(_ band: PEQBand) -> [Double] { AirohaPEQ.responseDB([band], at: freqs) }
        let heard = freqs.indices.filter { Self.heard.contains(freqs[$0]) }
        func energy(_ db: [Double]) -> Double { 10 * log10(heard.reduce(0) { $0 + pow(10, db[$1] / 10) } / Double(heard.count)) }

        guard let top = now.indices.max(by: { now[$0] < now[$1] }) else { return nil }
        let lifted = zip(now, response(lift)).map(+)
        let free = max(now[top], limitDB - MusicHeadroom.margin)
        guard let liftedPeak = lifted.max(), liftedPeak > free + 0.3 else { return nil }   // it fits as it is
        let wanted = energy(lifted) - 0.15

        // Left of the peak, on it (to balance what spills over from the sides), right of it.
        let peak = min(90, max(45, freqs[top])).rounded()
        func place(_ wanted: Double, _ range: ClosedRange<Double>) -> PEQBand {
            let own = bands.filter { $0.isPlainPeaking && range.contains($0.frequency) && (1...2.5).contains($0.q) }
                .min { abs(log($0.frequency / wanted)) < abs(log($1.frequency / wanted)) }
            return PEQBand(frequency: own?.frequency ?? wanted.rounded(), gain: 0, q: own?.q ?? Self.width)
        }
        let left = place(peak / 1.5, max(25, peak / 2.2)...(peak / 1.25))
        let middle = place(peak, (peak / 1.2)...(peak * 1.2))
        let right = place(peak * 1.5, (peak * 1.25)...(peak * 2.2))
        func band(_ place: PEQBand, _ gain: Double) -> PEQBand { var b = place; b.gain = gain; return b }
        let steps = Array(stride(from: 0, through: Self.maxFill, by: 0.5))
        let leftDB = steps.map { response(band(left, $0)) }, rightDB = steps.map { response(band(right, $0)) }
        let cuts = Array(stride(from: 0, through: -Self.maxFill, by: -0.5))
        let cutDB = cuts.map { response(band(middle, $0)) }

        for extra in stride(from: 0, to: lift.gain, by: 0.5) {
            var rest = lift
            rest.gain = extra
            let start = extra > 0 ? zip(now, response(rest)).map(+) : now
            let ceiling = max(free, start.max() ?? free) + 0.05
            guard ceiling < liftedPeak - 0.3 else { return nil }
            var best: (cost: Double, bands: [PEQBand])?
            for l in steps.indices {
                for r in steps.indices {
                    for c in cuts.indices {
                        let cost = steps[l] * steps[l] + steps[r] * steps[r] + cuts[c] * cuts[c]
                        if let best, cost >= best.cost { continue }
                        let sum = freqs.indices.map { start[$0] + leftDB[l][$0] + rightDB[r][$0] + cutDB[c][$0] }
                        guard sum.allSatisfy({ $0 <= ceiling }), energy(sum) >= wanted else { continue }
                        best = (cost, [band(left, steps[l]), band(middle, cuts[c]), band(right, steps[r]), rest].filter { $0.gain != 0 })
                    }
                }
            }
            if let best { return best.bands }
        }
        return nil
    }
}
