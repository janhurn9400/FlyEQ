import Foundation

/// Factory tunings FlyEQ knows without the earbuds at hand, from read-only dumps of real ones: they tell what an EQ
/// made on that model changes against its normal sound. Android mirror: `KnownTunings.kt`.
public enum KnownTunings {
    private static let curves: [String: [EQPreset: StockCurve]] = payloads.mapValues { rows in
        var out: [EQPreset: StockCurve] = [:]
        for (i, hex) in rows.enumerated() {
            let c = Array(hex.utf8)
            let bytes = stride(from: 0, to: c.count - 1, by: 2).compactMap { UInt8(String(decoding: c[$0...$0 + 1], as: UTF8.self), radix: 16) }
            if let preset = EQPreset(rawValue: UInt8(i)), let curve = StockCurve(nvkeyValue: bytes) { out[preset] = curve }
        }
        return out
    }

    /// The factory curves of a model (`CloneModels` id); empty when FlyEQ has none.
    public static func stock(model: String?) -> [EQPreset: StockCurve] { model.flatMap { curves[$0] } ?? [:] }
}

extension SharedPreset {
    /// The standard factory preset, the sound the earbuds have out of the box (SL EQ, Z EQ …).
    public static let standardPreset = EQPreset(rawValue: 0)!

    /// The same EQ carried over to other earbuds: what it changes against the standard factory tuning of the earbuds it
    /// was made on, put on top of the user's own standard tuning.
    ///
    /// A factory tuning mostly evens out the hardware (drivers, housing, seal), so the difference to it is the part that
    /// is taste and can travel; the absolute curve is not. It is an estimate: how far two factory tunings aim at the same
    /// sound is not known.
    ///
    /// `own`: the preset's curve as bands (the editor's reading of its mode).
    ///
    /// Nil when there is nothing to do (made on earbuds like the user's, or built on the standard preset, which every pair
    /// brings itself) or when it cannot be done (either tuning unknown, or too far off for the ten bands).
    public func adapted(bands own: [PEQBand], toModel model: String?, stock: [EQPreset: StockCurve]) -> SharedPreset? {
        guard !isMade(forModel: model, stock: stock), let theirModel = origin?.model,
              base != Self.standardPreset.rawValue, stock[Self.standardPreset] != nil else { return nil }
        let theirs = KnownTunings.stock(model: theirModel)
        guard let standard = theirs[Self.standardPreset] else { return nil }
        var start: StockCurve?
        if let base {
            // One model can ship with different tunings: only the one the EQ was really made on counts.
            guard let curve = EQPreset(rawValue: base).flatMap({ theirs[$0] }), curve.fingerprint == origin?.tuning else { return nil }
            start = curve
        }
        // Narrow dips and peaks of a factory tuning tame resonances of that hardware; only its broad shape travels.
        let tuning = Self.smoothed(zip(PEQFit.targetDB(base: start, user: []), standard.responseDB(at: PEQFit.grid)).map(-))
        let change = zip(AirohaPEQ.responseDB(own, at: PEQFit.grid), tuning).map(+)
        let gains = Self.octaveGains(change)
        let bands = Self.octaveBands(gains)
        // Judged where it is audible, with the gallery's measure for "sounds alike".
        let audible = PEQFit.grid.indices.filter { (30...16000).contains(PEQFit.grid[$0]) }
        let got = AirohaPEQ.responseDB(bands, at: audible.map { PEQFit.grid[$0] })
        guard SoundMatch.distance(got, audible.map { change[$0] }) <= SoundMatch.close else { return nil }
        let p = SharedPreset(name: name, author: author, base: Self.standardPreset.rawValue, curve: .graphic(gains), theme: theme, chip: chip)
        return try? p.validated()
    }

    /// The app's 10-band EQ: whole dB on fixed octaves, so the result stays easy to adjust by hand.
    static func octaveBands(_ gains: [Int]) -> [PEQBand] {
        zip(octaves, gains).map { PEQBand(frequency: $0, gain: Double($1), q: 1.4) }
    }
    private static let octaves: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// Octave gains whose summed response follows `db` (on `PEQFit.grid`), its average level left out.
    private static func octaveGains(_ db: [Double]) -> [Int] {
        let near = octaves.map { f in PEQFit.grid.indices.min { abs(log(PEQFit.grid[$0] / f)) < abs(log(PEQFit.grid[$1] / f)) }! }
        let level = near.reduce(0) { $0 + db[$1] } / Double(near.count)
        let target = near.map { db[$0] - level }
        var gains = target
        for _ in 0..<12 {
            let now = AirohaPEQ.responseDB(zip(octaves, gains).map { PEQBand(frequency: $0, gain: $1, q: 1.4) }, at: octaves)
            gains = zip(gains, zip(target, now)).map { g, t in min(max(g + 0.7 * (t.0 - t.1), -12), 12) }
        }
        return gains.map { Int($0.rounded()) }
    }

    /// Moving average one octave wide over `PEQFit.grid`.
    static func smoothed(_ db: [Double]) -> [Double] {
        db.indices.map { i in
            let near = db.indices.filter { abs(log2(PEQFit.grid[$0] / PEQFit.grid[i])) <= 0.5 }
            return near.reduce(0) { $0 + db[$1] } / Double(near.count)
        }
    }
}
