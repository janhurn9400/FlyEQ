import Foundation
import Testing
@testable import RaceKit

/// Factory tuning read from the real buds (shared/fixtures/stock-presets-ab1571.json) and the fit on top of it.
@Suite struct StockTuningTests {
    struct Fixture: Decodable {
        struct Preset: Decodable { let index: Int; let name: String; let payload: String }
        let presets: [Preset]
    }

    static let fixture: Fixture = {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1571.json")))
    }()

    static func curve(_ i: Int) -> StockCurve {
        StockCurve(nvkeyValue: bytes(fromHex: fixture.presets[i].payload)!)!
    }

    @Test func parsesAllPresets() {
        let counts = (0..<5).map { Self.curve($0).stages.count }
        #expect(counts == [10, 10, 9, 7, 2])
        #expect(Self.curve(0).sampleRate == 48000)
        #expect(abs(20 * log10(Self.curve(0).gain) - -4.0) < 0.1)
    }

    @Test func slEQShape() {
        // SL EQ cuts bass/low mids against the treble by about 10 dB (decoded on 2026-12-04).
        let r = Self.curve(0).responseDB(at: [200, 10000])
        #expect(r[1] - r[0] > 9 && r[1] - r[0] < 13)
    }

    @Test func rejectsGarbage() {
        #expect(StockCurve(nvkeyValue: [0, 0, 0]) == nil)
        #expect(StockCurve(nvkeyValue: [1, 0, 0, 0, 2, 0, 50, 0]) == nil)
    }

    @Test func fitsFactoryTuning() {
        for i in 0..<5 {
            let target = Self.curve(i).responseDB(at: PEQFit.grid)
            let bands = PEQFit.fit(target: target, bands: 10)
            #expect(bands.count == 10)
            #expect(PEQFit.rmsError(bands, target: target) < 0.6, "Preset \(i)")
            #expect((try? AirohaPEQ.validate(bands)) != nil)
        }
    }

    @Test func tunedWithUserCurveIsSendable() throws {
        let user = [32.0, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000].enumerated().map {
            PEQBand(frequency: $1, gain: [5, 5, 3, 1, 0, 0, 0, 0, 0, 0][$0], q: 1.4)
        }
        let base = Self.curve(0)
        let bands = PEQFit.tuned(base: base, user: user)
        let target = zip(base.responseDB(at: PEQFit.grid), AirohaPEQ.responseDB(user, at: PEQFit.grid)).map(+)
        #expect(PEQFit.rmsError(bands, target: target) < 0.8)
        let frame = try FlyccCommand.realtimePEQ(bands)
        #expect(OutgoingGuard.check(frame).allowed)
    }

    /// The closest fit of these EQs needs a master gain below the library's −12 dB and played up to 5 dB too loud.
    @Test func levelStaysReachable() {
        for (preset, gains) in Self.loudFits {
            let user = zip(PEQSlots.flatBands, gains).map { PEQBand(frequency: $0.frequency, gain: $1, q: 1.4) }
            let base = Self.curve(preset), target = PEQFit.targetDB(base: base, user: user)
            let bands = PEQFit.tuned(base: base, user: user)
            #expect(PEQFit.levelMiss(bands, targetDB: target) <= 0.5)
            #expect(PEQFit.rmsError(bands, target: target) < 0.9)
        }
    }

    static let loudFits: [(Int, [Double])] = [
        (2, [1, -3, -6, 4, 3, 5, -3, -4, -6, 5]),
        (1, [3, -1, -6, 3, 3, -3, -4, -1, -6, 1]),
        (1, [2, 4, -3, 5, 4, 3, -1, 1, 4, 5]),
        (2, [-2, 2, -3, -4, -6, -5, -4, -2, -2, 0]),
    ]
}
