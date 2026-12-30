import Foundation
import Testing
@testable import RaceKit

struct HelpTopicTests {
    private struct Fixture: Decodable {
        struct Case: Decodable { let text: String; let accepts: [HelpTopic] }
        let cases: [Case]
    }

    /// Nobody words a problem like the page does: most of what people type has to get there, not a chosen few.
    @Test func findsWhatPeopleSay() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../shared/fixtures/help-topics.json").standardized
        let cases = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).cases
        var first = 0, three = 0, about = 0, quiet = 0
        for c in cases {
            let found = HelpFinder.find(c.text)
            #expect(found.count <= 3 && Set(found).count == found.count)
            if c.accepts.isEmpty { if found.isEmpty { quiet += 1 }; continue }
            about += 1
            if let best = found.first, c.accepts.contains(best) { first += 1 }
            if !Set(found).isDisjoint(with: c.accepts) { three += 1 }
        }
        #expect(about > 120)
        #expect(Double(first) / Double(about) >= 0.9, "first: \(first) of \(about)")
        #expect(Double(three) / Double(about) >= 0.97, "among three: \(three) of \(about)")
        #expect(Double(quiet) / Double(cases.count - about) >= 0.75, "not about headphones: \(quiet) of \(cases.count - about)")
    }
}

@MainActor
struct SidesTests {
    private static let list: [UInt8] = [2, 0, 1, 0, 0, 0, 0x60, 0xF2, 1, 0, 0, 0, 0x7C, 0xF2]

    private func run(_ change: (MockBuds) -> Void = { _ in }) async throws -> (SidesReport, MockBuds) {
        let buds = MockBuds()
        buds.chipName = "AB1562E"
        buds.targets = [0, 0, 2, 8, 5, 7, 3, 5]
        let store: [UInt16: [UInt8]] = [0xF234: Self.list, 0xF260: [1, 2, 3], 0xF27C: [4, 5, 6],
                                        MusicLimiter.nvkey: [7, 8, 9], ChipInfo.firmwareKey: Array("V310.1.705.59".utf8)]
        buds.nvkeys = store
        buds.partnerNVKeys = store
        change(buds)
        let s = BudsSession(transport: buds)
        try await s.refresh()
        let before = buds.written.count
        let report = try await s.compareSides(pause: .milliseconds(5))
        // Reads only, straight and through the relay.
        for frame in buds.written[before...] {
            let p = try RaceFrame.decode(frame)
            let inner = p.id == RaceID.relay ? try RaceFrame.decode(Array(p.payload[2...])) : p
            #expect([RaceID.targets, RaceID.nvkeyRead].contains(inner.id))
        }
        return (report, buds)
    }

    @Test func bothTheSame() async throws {
        let (r, _) = try await run()
        #expect(SidesReport.Part.allCases.allSatisfy { r[$0] == .same })
        #expect(r.isComplete && !r.isDifferent)
    }

    @Test func findsTheDifference() async throws {
        let (eq, _) = try await run { $0.partnerNVKeys[0xF27C] = [4, 5, 7] }
        #expect(eq[.equalizers] == .different && eq[.bassFix] == .same && eq.isDifferent)
        let (fix, _) = try await run { $0.partnerNVKeys[MusicLimiter.nvkey] = [0, 0, 0] }
        #expect(fix[.bassFix] == .different && fix[.equalizers] == .same)
        let (list, _) = try await run { $0.partnerNVKeys[0xF234] = [0, 0] }
        #expect(list[.reachable] == .same && list[.equalizers] == .different)
    }

    @Test func oneCupOnly() async throws {
        let (r, _) = try await run { $0.targets = [0, 0] }
        #expect(r[.reachable] == .unread && r[.equalizers] == nil && !r.isComplete && r.isDifferent)
    }
}
