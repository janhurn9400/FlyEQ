import Foundation
import Testing
@testable import RaceKit

struct MusicHeadroomTests {
    static func key(threshold: Double, output: Double, on: UInt8 = 1, count: Int = 960) -> [UInt8] {
        var v = [UInt8](repeating: 0, count: count)
        v[0] = on
        for (at, db) in [(0x44, threshold), (0x50, output)] {
            let raw = UInt32((134_217_728 * pow(10, db / 20)).rounded())
            for i in 0..<4 { v[at + i] = UInt8(raw >> (8 * UInt32(i)) & 0xFF) }
        }
        return v
    }

    @Test func readsTheLimit() {
        #expect(MusicLimiter(nvkeyValue: Self.key(threshold: -5, output: -5))?.limitDB == -5)
        #expect(MusicLimiter(nvkeyValue: Self.key(threshold: 0, output: 0))?.limitDB == 0)
        // No limit reached: full scale stays the ceiling.
        #expect(MusicLimiter(nvkeyValue: Self.key(threshold: 6, output: 6))?.limitDB == 0)
        #expect(MusicLimiter(nvkeyValue: Self.key(threshold: -5, output: -5, on: 0)) == nil)
        #expect(MusicLimiter(nvkeyValue: Self.key(threshold: -5, output: -5, count: 264)) == nil)
        #expect(MusicLimiter(nvkeyValue: [UInt8](repeating: 0, count: 960)) == nil)
        #expect(MusicLimiter(nvkeyValue: []) == nil)
    }

    private func bands(_ gains: [Double]) -> [PEQBand] {
        zip([32.0, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], gains).map { PEQBand(frequency: $0, gain: $1, q: 1.4) }
    }

    /// "Clean Punch Final" was tuned by ear on the headphones to fit under a limit of 0 dB: nothing may be added.
    @Test func tunedEQStaysAsItIs() {
        let final = bands([-4.4, 1.3, -4.6, -5, -0.3, -1.4, -1.3, 0.1, -2.9, -3.9])
        #expect(MusicHeadroom.trim(bands: final, masterGain: 0, limitDB: 0) == 0)
        let stock = MusicHeadroom.trim(bands: final, masterGain: 0, limitDB: -5)
        #expect(stock < -4 && stock > -5.5)
        // Headroom the EQ already has counts.
        #expect(MusicHeadroom.trim(bands: final, masterGain: -6, limitDB: -5) == 0)
    }

    @Test func boostGetsRoomAndNothingClips() {
        let punch = bands([-3.9, 4.5, -4.5, -2.5, 2.5, 0.5, 1.5, 2.5, 0.3, 0])
        let trim = MusicHeadroom.trim(bands: punch, masterGain: 0, limitDB: 0)
        #expect(trim < -2.8 && trim > -4)
        // Treble alone only has to stay below full scale, whatever the limit is.
        let treble = [PEQBand(frequency: 4000, gain: 6, q: 1)]
        let a = MusicHeadroom.trim(bands: treble, masterGain: 0, limitDB: 0)
        #expect(a < -5 && a > -7)
        #expect(MusicHeadroom.trim(responseDB: [1], limitDB: 0) == 0)
    }

    /// The factory tunings of the Max V3 TB boost the bass far above the limit; the master gain has room for it.
    @Test func factoryTunings() throws {
        struct Fixture: Decodable { let nvkeys: [String: String] }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1562e.json")))
        for key in ["0xF260", "0xF261", "0xF262"] {
            let hex = Array(try #require(f.nvkeys[key]).filter { $0.isHexDigit })
            let bytes = stride(from: 0, to: hex.count - 1, by: 2).map { UInt8(String(hex[$0...$0 + 1]), radix: 16)! }
            let base = try #require(StockCurve(nvkeyValue: bytes))
            let fitted = PEQFit.tuned(base: base, user: [])
            let master = PEQFit.levelMatchedMaster(fitted, targetDB: PEQFit.targetDB(base: base, user: []))
            let raised = MusicHeadroom.trim(bands: fitted, masterGain: master, limitDB: 0)
            let stock = MusicHeadroom.trim(bands: fitted, masterGain: master, limitDB: -5)
            #expect(raised < -3 && stock < raised - 3)
        }
    }
}
