import Foundation
import Testing
@testable import RaceKit

/// An unchanged custom EQ on top of a factory preset must play at the preset's level (user report 2026-12-04:
/// "Electric Sound" as custom EQ was louder than the preset; measured +2 … +7 dB before the fix).
@Suite struct LevelMatchTests {
    @Test(arguments: 0..<5) func unchangedCustomEQMatchesPresetLevel(_ i: Int) throws {
        let stock = StockTuningTests.curve(i)
        let bands = PEQFit.tuned(base: stock, user: [])
        let master = PEQFit.levelMatchedMaster(bands, targetDB: PEQFit.targetDB(base: stock, user: []))
        let payload = try AirohaPEQ.realtimePayload(bands, masterGain: master)
        let sent = try #require(StockCurve(nvkeyValue: Array(payload.dropFirst())))
        let f: [Double] = [100, 250, 1000, 4000, 10000]
        let diff = zip(sent.responseDB(at: f), stock.responseDB(at: f)).map { $0 - $1 }
        let mean = diff.reduce(0, +) / Double(diff.count)
        #expect(abs(mean) < 0.5, "Preset \(i): \(diff)")
    }

    @Test func flatBaseStaysNearUnity() throws {
        let user = [PEQBand(frequency: 1000, gain: -3, q: 1)]
        let master = PEQFit.levelMatchedMaster(user, targetDB: PEQFit.targetDB(base: nil, user: user))
        let payload = try AirohaPEQ.realtimePayload(user, masterGain: master)
        let sent = try #require(StockCurve(nvkeyValue: Array(payload.dropFirst())))
        #expect(abs(sent.responseDB(at: [200])[0]) < 0.5)  // away from the cut: about 0 dB
    }

    /// Unchanged custom EQ = preset curve: the fit starts from the factory stages (2026-12-04: worst error was
    /// 1.1 dB at 9 kHz on SL EQ and 1.2 dB at 4 kHz on Electric Sound before).
    @Test(arguments: 0..<5) func unchangedCustomEQMatchesPresetShape(_ i: Int) {
        let stock = StockTuningTests.curve(i)
        let target = stock.responseDB(at: PEQFit.grid)
        let bands = PEQFit.tuned(base: stock, user: [])
        #expect(PEQFit.rmsError(bands, target: target) < 0.25, "Preset \(i)")
    }
}
