import Foundation
import Testing
@testable import RaceKit

/// "More bass" with Clean Bass on: next to the peak first, so the EQ plays as loud as it can.
struct BassRoomTests {
    private func graphic(_ gains: [Double]) -> [PEQBand] {
        zip([32.0, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], gains).map { PEQBand(frequency: $0, gain: $1, q: 1.4) }
    }
    /// The gallery's "Clean Punch": a narrow peak at 64 Hz.
    private var cleanPunch: [PEQBand] { graphic([-3.9, 4.5, -4.5, -2.5, 2.5, 0.5, 1.5, 2.5, 0.3, 0]) }
    private let room = BassRoom(base: nil, extra: [], limitDB: 0)

    private func change(_ text: String, _ strength: Double = 1) -> EQChange {
        EQChange(text: text, edits: EQTuner.parse(text).edits, strength: strength)
    }
    private func trim(_ bands: [PEQBand]) -> Double {
        MusicHeadroom.trim(responseDB: PEQFit.targetDB(base: nil, user: bands), limitDB: 0)
    }
    /// Bass energy against the mids, the way the wish is meant.
    private func bass(_ bands: [PEQBand]) -> Double {
        let db = PEQFit.targetDB(base: nil, user: bands)
        func mean(_ range: ClosedRange<Double>) -> Double {
            let v = zip(PEQFit.grid, db).filter { range.contains($0.0) }.map { pow(10, $0.1 / 10) }
            return 10 * log10(v.reduce(0, +) / Double(v.count))
        }
        return mean(30...125) - mean(300...6000)
    }

    @Test(arguments: ["a bit more bass", "more bass", "a lot more bass"])
    func asMuchBassForLessLevel(_ wish: String) {
        var plain = EQChangeLog(origin: cleanPunch), smart = EQChangeLog(origin: cleanPunch)
        let a = plain.update(cleanPunch) { $0.append(change(wish)) }
        let b = smart.update(cleanPunch, room: room) { $0.append(change(wish)) }
        // Ten bands are not enough for all of it: the curve that is fitted again must still be the one meant.
        let meant = PEQFit.targetDB(base: nil, user: cleanPunch + smart.changes[0].bands), got = PEQFit.targetDB(base: nil, user: b)
        let off = zip(meant, got).map { abs($0 - $1) }.max() ?? 0
        #expect(off < 0.5)
        #expect(smart.changes[0].fill != nil)
        #expect(b.count <= AirohaPEQ.maxBands)
        #expect(trim(b) > trim(a) + 0.8)
        #expect(bass(b) > bass(a) - 0.5)
        // And back exactly.
        #expect(smart.update(b) { $0.removeAll() } == cleanPunch)
    }

    @Test func aSmallWishCostsNoLevel() {
        var log = EQChangeLog(origin: cleanPunch)
        let b = log.update(cleanPunch, room: room) { $0.append(change("a bit more bass")) }
        #expect(trim(b) > trim(cleanPunch) - 0.5)
    }

    @Test func withRoomLeftTheLiftStaysPlain() {
        let quiet = graphic([-8, -8, -8, -2, 0, 0, 0, 0, 0, 0])
        var log = EQChangeLog(origin: quiet)
        _ = log.update(quiet, room: room) { $0.append(change("a bit more bass")) }
        #expect(log.changes[0].fill == nil)
        // Less bass and other wishes have nothing to fill.
        _ = log.update(quiet, room: room) { $0.append(change("less bass")); $0.append(change("more treble")) }
        #expect(log.changes.allSatisfy { $0.fill == nil })
    }

    @Test func onlyATouchedChangeIsWorkedOutAgain() throws {
        var log = EQChangeLog(origin: cleanPunch)
        let one = log.update(cleanPunch) { $0.append(change("a bit more bass")) }
        #expect(log.changes[0].fill == nil)                       // Clean Bass was off
        let off = log.update(one, room: room) { $0[0].isOn = false }
        #expect(log.update(off, room: room) { $0[0].isOn = true } == one)
        let stronger = log.update(one, room: room) { $0[0].strength = 1.25 }
        let fill = try #require(log.changes[0].fill)
        let back = try JSONDecoder().decode(EQChangeLog.self, from: JSONEncoder().encode(log))
        #expect(back.changes[0].fill == fill)
        let none = log.update(stronger, room: room) { $0[0].isOn = false }
        #expect(none == cleanPunch)
        #expect(log.update(none, room: room) { $0[0].isOn = true } == stronger)
    }

    /// On the Max V3 TB's own factory tunings: never quieter than the plain lift, and as much bass.
    @Test func neverWorseOnTheFactoryTunings() throws {
        struct Fixture: Decodable { let nvkeys: [String: String] }
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../shared/fixtures/stock-presets-ab1562e.json").standardized
        let keys = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).nvkeys
        for key in ["0xF260", "0xF261", "0xF262"] {
            let text = Array(try #require(keys[key]))
            let bytes = stride(from: 0, to: text.count - 1, by: 2).map { UInt8(String(text[$0...($0 + 1)]), radix: 16)! }
            let base = try #require(StockCurve(nvkeyValue: bytes))
            func level(_ bands: [PEQBand]) -> Double {
                MusicHeadroom.trim(responseDB: PEQFit.targetDB(base: base, user: bands), limitDB: 0)
            }
            for wish in ["a bit more bass", "more bass", "a lot more bass"] {
                var plain = EQChangeLog(origin: []), smart = EQChangeLog(origin: [])
                let a = plain.update([]) { $0.append(change(wish)) }
                let b = smart.update([], room: BassRoom(base: base, extra: [], limitDB: 0)) { $0.append(change(wish)) }
                #expect(level(b) >= level(a) - 0.05)
            }
        }
    }
}
