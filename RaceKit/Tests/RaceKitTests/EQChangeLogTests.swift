import Foundation
import Testing
@testable import RaceKit

struct EQChangeLogTests {
    private func change(_ text: String) -> EQChange { EQChange(text: text, edits: EQTuner.parse(text).edits) }
    private let mine = [PEQBand(frequency: 500, gain: 3, q: 1), PEQBand(frequency: 4000, gain: -2, q: 1.4)]
    private func graphic(_ gains: [Double]) -> [PEQBand] {
        zip([32.0, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], gains).map { PEQBand(frequency: $0, gain: $1, q: 1.4) }
    }
    private func response(_ bands: [PEQBand]) -> [Double] { PEQFit.targetDB(base: nil, user: bands) }
    private func distance(_ a: [PEQBand], _ b: [PEQBand]) -> Double {
        zip(response(a), response(b)).map { abs($0 - $1) }.max() ?? 0
    }

    @Test func turningOffGivesTheOldCurveBackExactly() {
        var log = EQChangeLog(origin: mine)
        let bass = change("a bit more bass"), treble = change("much less treble")
        let one = log.update(mine) { $0.append(bass) }
        let two = log.update(one) { $0.append(treble) }
        #expect(two.count == 4)
        #expect(!log.isEditedByHand(two))
        // The older one alone, then both.
        let onlyTreble = log.update(two) { $0[0].isOn = false }
        #expect(onlyTreble == mine + treble.bands)
        let none = log.update(onlyTreble) { $0[1].isOn = false }
        #expect(none == mine)
        #expect(!log.hasActive)
        let again = log.update(none) { $0[0].isOn = true; $0[1].isOn = true }
        #expect(again == two)
    }

    @Test func strengthScalesOnlyThatChange() {
        var log = EQChangeLog(origin: mine)
        let one = log.update(mine) { $0.append(change("more bass")) }
        let softer = log.update(one) { $0[0].strength = 0.5 }
        #expect(softer.prefix(2) == mine[...])
        #expect(abs(softer[2].gain - one[2].gain / 2) < 0.06)
    }

    @Test func theUsersOwnEditsStay() {
        var log = EQChangeLog(origin: mine)
        var bands = log.update(mine) { $0.append(change("more bass")) }
        bands[0].gain = 6                                         // the user's own band
        #expect(log.isEditedByHand(bands))
        var expected = mine
        expected[0].gain = 6
        let off = log.update(bands) { $0[0].isOn = false }
        #expect(off == expected)
        #expect(log.update(off) { $0[0].isOn = true } == bands)
        // Also when the user moved the described band itself: its share is balanced, on and off again changes nothing.
        bands[2].gain += 1
        let without = log.update(bands) { $0[0].isOn = false }
        #expect(distance(without, expected + [PEQBand(frequency: bands[2].frequency, gain: 1, q: bands[2].q)]) < 0.25)
        #expect(log.update(without) { $0[0].isOn = true } == bands)
    }

    @Test func aFullEQStaysWithinTenBandsAndComesBack() {
        let full = graphic([4, 3, 1, 0, -1, -2, 1, 2, 3, 2])
        var log = EQChangeLog(origin: full)
        var bands = full
        for wish in ["a bit more bass", "less harsh", "warmer"] { bands = log.update(bands) { $0.append(change(wish)) } }
        #expect(bands.count <= AirohaPEQ.maxBands)
        #expect(log.update(bands) { $0.removeAll() } == full)
    }

    @Test func aFlatStartLeavesNoEmptyBandsAndOldChangesMergeIntoTheStart() {
        let flat = graphic(Array(repeating: 0, count: 10))
        var log = EQChangeLog(origin: flat)
        var bands = log.update(flat) { $0.append(change("more bass")) }
        #expect(bands.count == 1)
        for _ in 0..<EQChangeLog.maxChanges { bands = log.update(bands) { $0.append(change("a touch more treble")) } }
        #expect(log.changes.count == EQChangeLog.maxChanges)
        #expect(log.update(bands) { $0.removeAll() }.map(\.frequency) == [60])
    }

    @Test func survivesStoring() throws {
        var log = EQChangeLog(origin: mine)
        let bands = log.update(mine) { $0.append(change("a bit more bass")) }
        let back = try JSONDecoder().decode(EQChangeLog.self, from: JSONEncoder().encode(log))
        #expect(back == log)
        #expect(!back.isEditedByHand(bands))
    }
}
