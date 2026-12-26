import Foundation
import Testing
@testable import RaceKit

/// Carrying an EQ over to other earbuds, on the real factory tunings (Pro 2 V5.3 TB and Max V3 TB).
struct KnownTuningsTests {
    static let pro = KnownTunings.stock(model: "tb-pro2-v5.3")
    static let max = KnownTunings.stock(model: "tb-max-v3")
    static let bands = [(32.0, -3.9), (64, 4.5), (125, -4.5), (250, -2.5), (500, 2.5), (1000, 0.5), (2000, 1.5), (4000, 2.5), (8000, 0.3)]
        .map { PEQBand(frequency: $0.0, gain: $0.1, q: 1.4) }

    static func preset(base: UInt8?, on model: String?, tuning: UInt32? = nil) -> SharedPreset {
        SharedPreset(name: "Test", author: "someone", base: base, curve: .parametric(bands), theme: 3,
                     origin: .init(device: "Other", model: model, tuning: tuning))
    }

    /// Level does not count: the difference of two curves without their mean, in dB RMS.
    static func shapeError(_ a: [Double], _ b: [Double]) -> Double { SoundMatch.distance(a, b) }

    @Test func tablesMatchTheDumps() throws {
        #expect(Self.pro.count == 5 && Self.max.count == 3)
        for i in 0..<5 { #expect(Self.pro[EQPreset(rawValue: UInt8(i))!] == StockTuningTests.curve(i)) }
        #expect(KnownTunings.stock(model: "tb-pro3-v7").isEmpty && KnownTunings.stock(model: nil).isEmpty)
    }

    /// What the EQ changes against the standard tuning stays the same on both.
    @Test(arguments: [("tb-max-v3", "tb-pro2-v5.3"), ("tb-pro2-v5.3", "tb-max-v3")])
    func flatPresetKeepsItsChange(from: String, to: String) throws {
        let mine = KnownTunings.stock(model: to), theirs = KnownTunings.stock(model: from)
        let p = Self.preset(base: nil, on: from)
        let a = try #require(p.adapted(bands: Self.bands, toModel: to, stock: mine))
        #expect(a.base == 0 && a.name == "Test" && a.author == "someone" && a.theme == 3 && a.origin == nil)
        guard case .graphic(let gains) = a.curve else { Issue.record("not graphic"); return }
        let new = SharedPreset.octaveBands(gains)
        let f = SoundMatch.frequencies
        let change = zip(AirohaPEQ.responseDB(Self.bands, at: f), theirs[SharedPreset.standardPreset]!.responseDB(at: f)).map(-)
        #expect(Self.shapeError(AirohaPEQ.responseDB(new, at: f), change) < 2)
        #expect(new.allSatisfy { abs($0.gain) < 12 })
        // Same numbers as the Kotlin test.
        #expect(gains == (to == "tb-max-v3" ? [-4, 6, -1, 1, 2, -1, -2, 4, -2, -4] : [-10, 4, 1, -1, 0, 0, 1, 1, 2, 1]))
        // Sent as usual: factory tuning + bands still fit ten bands.
        let sent = PEQFit.tuned(base: mine[SharedPreset.standardPreset]!, user: new)
        #expect(PEQFit.rmsError(sent, target: PEQFit.targetDB(base: mine[SharedPreset.standardPreset]!, user: new)) < 1)
    }

    /// Preset 1 is "Pure Voice" on the Pro 2 but "Ultra Bass" on the Max: the index alone would pick the wrong sound.
    @Test func presetBasesAreTranslated() throws {
        let voice = try #require(Self.pro[EQPreset(rawValue: 1)!])
        let p = Self.preset(base: 1, on: "tb-pro2-v5.3", tuning: voice.fingerprint)
        let a = try #require(p.adapted(bands: Self.bands, toModel: "tb-max-v3", stock: Self.max))
        #expect(a.base == 0)
        // Made on another tuning of the same model: not known, so not guessed.
        #expect(Self.preset(base: 1, on: "tb-pro2-v5.3", tuning: 1).adapted(bands: Self.bands, toModel: "tb-max-v3", stock: Self.max) == nil)
    }

    @Test func nothingToAdapt() {
        func adapted(_ p: SharedPreset, _ model: String?, _ stock: [EQPreset: StockCurve]) -> SharedPreset? {
            p.adapted(bands: Self.bands, toModel: model, stock: stock)
        }
        #expect(adapted(Self.preset(base: nil, on: "tb-max-v3"), "tb-max-v3", Self.max) == nil)       // same model
        #expect(adapted(Self.preset(base: 0, on: "tb-max-v3", tuning: 5), "tb-pro2-v5.3", Self.pro) == nil)  // standard base
        #expect(adapted(Self.preset(base: nil, on: "tb-pro3-v7"), "tb-max-v3", Self.max) == nil)      // tuning unknown
        #expect(adapted(Self.preset(base: nil, on: nil), "tb-max-v3", Self.max) == nil)
        #expect(adapted(Self.preset(base: nil, on: "tb-max-v3"), "tb-pro2-v5.3", [:]) == nil)         // own not read
    }
}
