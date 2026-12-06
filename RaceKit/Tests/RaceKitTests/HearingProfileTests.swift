import Foundation
import Testing
@testable import RaceKit

/// Hearing test math, same vectors as the Kotlin tests (shared/fixtures/hearing-profile.json).
@Suite struct HearingProfileTests {
    struct Fixture: Codable {
        struct Case: Codable {
            let name: String
            let left, right: [Double]
            let strength: Double
            var gains: [Double]?
            var balance: Double?
        }
        struct Search: Codable {
            let name: String
            let `catch`: Bool
            let events: String
            var threshold: Double?
            var heard: [Double]?
            var falseTaps: Int?
            var done: Bool?
        }
        let comment: String
        var cases: [Case]
        var searches: [Search]
    }

    static let url = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../shared/fixtures/hearing-profile.json").standardized

    static func run(_ s: Fixture.Search) -> HearingSearch {
        var search = HearingSearch(catchTrial: s.catch)
        for e in s.events { e == "h" ? search.tap() : search.timeout() }
        return search
    }

    @Test func matchesFixture() throws {
        var f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: Self.url))
        // FLYEQ_WRITE_FIXTURE=1 swift test --filter HearingProfile: (re)writes the expected values.
        let write = ProcessInfo.processInfo.environment["FLYEQ_WRITE_FIXTURE"] == "1"
        for i in f.cases.indices {
            let c = f.cases[i]
            let gains = HearingProfile.gains(left: c.left, right: c.right, strength: c.strength)
            let balance = (HearingProfile.balance(left: c.left, right: c.right) * 10).rounded() / 10
            if write { f.cases[i].gains = gains; f.cases[i].balance = balance; continue }
            #expect(gains == c.gains, "\(c.name)")
            #expect(balance == c.balance, "\(c.name)")
        }
        for i in f.searches.indices {
            let s = Self.run(f.searches[i])
            if write {
                f.searches[i].threshold = s.threshold
                f.searches[i].heard = s.heard
                f.searches[i].falseTaps = s.falseTaps
                f.searches[i].done = s.current == nil
                continue
            }
            let x = f.searches[i]
            #expect(s.threshold == x.threshold && s.heard == x.heard && s.falseTaps == x.falseTaps
                    && (s.current == nil) == x.done, "\(x.name)")
        }
        if write {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(f).write(to: Self.url)
        }
    }

    @Test func lowPitchesAreLimited() {
        let left: [Double] = [-70, -65, -72.5, -75, -75, -85, -80, -75]
        let right: [Double] = [-65, -60, -72.5, -80, -80, -85, -80, -70]
        let g = HearingProfile.gains(left: left, right: right, strength: 1)
        #expect(g[0...4].allSatisfy { $0 <= HearingProfile.lowBoostLimit })
        // Below 250 Hz (not tested) the 250 Hz boost carries on instead of cutting the bass.
        #expect(g[0] > 0 && g[1] > 0 && g[2] > 0)
        #expect((HearingProfile.lowLoss(left: left, right: right) ?? 0) > 15)
        let normal = HearingProfile.reference.map { $0 - 90 }
        #expect(HearingProfile.lowLoss(left: normal, right: normal) == nil)
    }

    @Test func normalHearingGivesFlatCurve() {
        let normal = HearingProfile.reference.map { $0 - 90 }
        #expect(HearingProfile.gains(left: normal, right: normal).allSatisfy { $0 == 0 })
    }

    @Test func highFrequencyLossBoostsTreble() {
        var t = HearingProfile.reference.map { $0 - 90 }
        t[6] += 20; t[7] += 30
        let g = HearingProfile.gains(left: t, right: t)
        #expect(g[8] > 4 && g[5] == 0 && g.allSatisfy { (0...12).contains($0) })
    }

    @Test func searchTakesFirstLevelHeard() {
        var s = HearingSearch(catchTrial: true, startLevel: -80)
        s.timeout()                                // -80
        #expect(s.current == .init(level: nil))    // catch step after the first counted step
        s.timeout()
        #expect(s.current?.level == -75)
        s.tap()
        #expect(s.threshold == -75 && s.current == nil && s.falseTaps == 0)
    }

    @Test func tapAtSilenceRestartsLower() {
        var s = HearingSearch(catchTrial: true, startLevel: -60)
        s.timeout()                                // -60, then silence
        s.tap()                                    // false tap
        #expect(s.falseTaps == 1 && s.current?.level == -65)
        s.timeout(); s.tap()                       // -60 heard
        #expect(s.threshold == -60)
    }

    @Test func orientationRunIsCoarseAndNotCounted() {
        var s = HearingSearch(catchTrial: false, orient: true)
        for _ in 0..<2 { s.timeout() }  // -90, -80
        #expect(s.current?.level == -70)
        s.tap()                          // orientation: not counted, the counted run starts at -85
        #expect(s.heard.isEmpty && s.current?.level == -85)
        s.timeout(); s.timeout(); s.tap()  // -75
        #expect(s.threshold == -75)
    }

    @Test func startsBelowEstimate() {
        #expect(HearingSearch.startLevel(estimate: nil) == HearingSearch.start)
        #expect(HearingSearch.startLevel(estimate: -70) == -80)
        #expect(HearingSearch.startLevel(estimate: -95) == HearingSearch.start)
        #expect(HearingSearch.startLevel(estimate: 5) == HearingSearch.ceiling)
        #expect(HearingSearch(catchTrial: false, startLevel: -80).current?.level == -80)
    }
}
