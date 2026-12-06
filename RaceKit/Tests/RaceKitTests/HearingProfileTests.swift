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
            var runs: [Double]?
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
                f.searches[i].runs = s.runs
                f.searches[i].falseTaps = s.falseTaps
                f.searches[i].done = s.current == nil
                continue
            }
            let x = f.searches[i]
            #expect(s.threshold == x.threshold && s.runs == x.runs && s.falseTaps == x.falseTaps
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

    // Plausibility, not just consistency: results a listener would expect, independent of how the reference is built.

    /// The same level heard at every frequency (uncalibrated earbuds, normal ears) must not turn into a treble boost:
    /// the free-field reference gave +6 dB at 4 kHz here.
    @Test func equalThresholdsGiveAlmostNothing() {
        let flat = [Double](repeating: -90, count: 8)
        #expect(HearingProfile.gains(left: flat, right: flat).allSatisfy { $0 <= 1 })
    }

    /// A typical mild age-related loss (treble falling off from 2 kHz, up to 25 dB at 8 kHz) gets a few dB in the
    /// treble at the default strength, nothing below 2 kHz.
    @Test func mildTrebleLossGetsAFewDB() {
        let t = zip(HearingProfile.reference, [0.0, 0, 0, 5, 10, 15, 20, 25]).map { $0 - 100 + $1 }
        let g = HearingProfile.gains(left: t, right: t)
        #expect(g[8] >= 2 && g[8] <= 4)
        #expect(g[0..<6].allSatisfy { $0 == 0 })
    }

    /// A large loss never goes past the cap, even at full strength.
    @Test func largeLossStaysCapped() {
        let t = zip(HearingProfile.reference, [10.0, 10, 15, 30, 45, 55, 60, 70]).map { $0 - 100 + $1 }
        let g = HearingProfile.gains(left: t, right: t, strength: 1)
        #expect(g.max() == HearingProfile.maxBoost && g.allSatisfy { $0 >= 0 })
    }

    @Test func normalHearingGivesFlatCurve() {
        let normal = HearingProfile.reference.map { $0 - 90 }
        #expect(HearingProfile.gains(left: normal, right: normal).allSatisfy { $0 == 0 })
    }

    @Test func highFrequencyLossBoostsTreble() {
        var t = HearingProfile.reference.map { $0 - 90 }
        t[6] += 20; t[7] += 30
        let g = HearingProfile.gains(left: t, right: t)
        #expect(g[8] >= 4 && g[5] == 0 && g.allSatisfy { (0...HearingProfile.maxBoost).contains($0) })
    }

    @Test func coarseThenFineRun() {
        var s = HearingSearch(catchTrial: true, startLevel: -80)
        s.timeout()                                // -80
        #expect(s.current == .init(level: nil))    // catch step in the coarse run
        s.timeout()
        #expect(s.current?.level == -75)
        s.tap()                                    // coarse: heard at -75, counts -77.5
        #expect(s.current?.level == -82.5)         // fine run 7.5 dB below
        s.timeout(); s.timeout()                   // -82.5, -80
        s.tap()                                    // fine: heard at -77.5, counts -78.75
        #expect(s.runs == [-77.5, -78.75] && s.current == nil && s.falseTaps == 0)
        #expect(s.threshold == -78.125)
    }

    @Test func runsFarApartNeedAThird() {
        var s = HearingSearch(catchTrial: false, startLevel: -60)
        s.timeout(); s.tap()                       // coarse: -55 → -57.5
        // Fine from -62.5: not heard up to -45 (a lapse).
        for _ in 0..<7 { s.timeout() }
        s.tap()                                    // -45 → -46.25, 11.25 dB from the coarse run
        #expect(s.current?.level == -65)           // third run below both
        s.timeout(); s.timeout(); s.tap()          // -60 → -61.25
        #expect(s.runs.count == 3 && s.threshold == -57.5)
    }

    @Test func tapAtFirstToneRestartsLower() {
        var s = HearingSearch(catchTrial: false, startLevel: -70)
        s.tap()                                    // heard right away: not counted
        #expect(s.runs.isEmpty && s.current?.level == -80)
        s.timeout(); s.tap()                       // -75 → -77.5
        #expect(s.runs == [-77.5])
        // At the floor nothing lower is possible: a tap there counts.
        var f = HearingSearch(catchTrial: false, startLevel: HearingSearch.start)
        f.tap()
        #expect(f.runs == [HearingSearch.start])
    }

    @Test func tapAtSilenceRestartsLower() {
        var s = HearingSearch(catchTrial: true, startLevel: -60)
        s.timeout()                                // -60, then silence
        s.tap()                                    // false tap
        #expect(s.falseTaps == 1 && s.current?.level == -65)
        s.timeout(); s.tap()                       // -60 heard → -62.5
        #expect(s.runs == [-62.5])
    }

    @Test func orientationRunIsCoarseAndNotCounted() {
        var s = HearingSearch(catchTrial: false, orient: true)
        for _ in 0..<2 { s.timeout() }  // -90, -80
        #expect(s.current?.level == -70)
        s.tap()                          // orientation: not counted, the coarse run starts at -85
        #expect(s.runs.isEmpty && s.current?.level == -85)
        s.timeout(); s.timeout(); s.tap()  // -75 → -77.5
        #expect(s.runs == [-77.5])
    }

    @Test func notHeardEndsAfterTheCoarseRun() {
        var s = HearingSearch(catchTrial: false, startLevel: -30)
        for _ in 0..<3 { s.timeout() }  // -30, -25, -20
        #expect(s.current == nil && s.notHeard && s.threshold == HearingSearch.ceiling + HearingSearch.step)
    }

    @Test func nearestMeasuredFrequency() {
        var v = [Double?](repeating: nil, count: 8)
        #expect(HearingProfile.nearestMeasured(1, in: v) == nil)
        v[2] = -80; v[7] = -60                     // 1 kHz and 8 kHz measured
        #expect(HearingProfile.nearestMeasured(1, in: v) == -80)  // 500 Hz starts from 1 kHz, not from 8 kHz
        #expect(HearingProfile.nearestMeasured(6, in: v) == -60)
    }

    @Test func lowPitchesDoNotSetTheReference() {
        var t = HearingProfile.reference.map { $0 - 80 }
        t[0] -= 15; t[1] -= 15                     // bass heard much better (bass-heavy earbuds, tight seal)
        #expect(HearingProfile.gains(left: t, right: t).allSatisfy { $0 == 0 })
    }

    @Test func startsBelowEstimate() {
        #expect(HearingSearch.startLevel(estimate: nil) == HearingSearch.start)
        #expect(HearingSearch.startLevel(estimate: -70) == -80)
        #expect(HearingSearch.startLevel(estimate: -95) == HearingSearch.start)
        #expect(HearingSearch.startLevel(estimate: 5) == HearingSearch.ceiling)
        #expect(HearingSearch(catchTrial: false, startLevel: -80).current?.level == -80)
    }
}
