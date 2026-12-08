import Foundation
import Testing
@testable import RaceKit

/// "Find my sound" search, same vectors as the Kotlin tests (shared/fixtures/preference-search.json).
struct PreferenceSearchTests {
    struct Fixture: Decodable {
        struct Case: Decodable {
            var name: String
            var answers: [PreferenceSearch.Choice]
            var pairs: [PairRow]
            var tone: [Double]
            var checks: [Bool]
        }
        /// [axis, first, second, isCheck]
        struct PairRow: Decodable {
            var axis: Int, first: [Double], second: [Double], isCheck: Bool
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                axis = try c.decode(Int.self)
                first = try c.decode([Double].self)
                second = try c.decode([Double].self)
                isCheck = try c.decode(Bool.self)
            }
        }
        var cases: [Case]
    }

    static let url = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../shared/fixtures/preference-search.json").standardized

    @Test func matchesFixture() throws {
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: Self.url))
        #expect(f.cases.count >= 4)
        for c in f.cases {
            var s = PreferenceSearch(sides: Array(repeating: false, count: 20))
            #expect(c.pairs.count == c.answers.count, "\(c.name)")
            for (row, answer) in zip(c.pairs, c.answers) {
                let p = try #require(s.current, "\(c.name)")
                #expect(p.axis == row.axis && p.first == row.first && p.second == row.second && p.isCheck == row.isCheck,
                        "\(c.name): \(p)")
                s.answer(answer)
            }
            #expect(s.isFinished, "\(c.name)")
            #expect(s.tone == c.tone, "\(c.name)")
            #expect(s.checks == c.checks, "\(c.name)")
            #expect(s.remainingAtMost == 0, "\(c.name)")
        }
    }

    @Test func checksSwapTheSides() {
        var s = PreferenceSearch(sides: [true, false, false, false, false, false, false, false])
        #expect(s.current?.swapped == true)
        s.answer(.second)  // bass +6
        s.answer(.second)  // mids +6
        s.answer(.same)    // treble neutral
        s.answer(.second)  // bass refined to 3
        s.answer(.second)  // mids refined to 3
        let first = s.current
        #expect(first?.isCheck == true && first?.axis == 0 && first?.swapped == false)
        s.answer(.second)
        #expect(s.current?.isCheck == true && s.current?.axis == 1 && s.current?.swapped == true)
        s.answer(.second)
        #expect(s.isFinished && s.tone == [3, 3, 0] && s.checks == [true, true])
    }

    @Test func neverMoreThanTheMaximumAndAlwaysInRange() {
        // Every answer sequence ends within the maximum, inside ±6 dB, with an honest progress bound.
        let options: [PreferenceSearch.Choice] = [.first, .second, .same, .skip]
        for seed in 0..<3000 {
            var rng = seed
            var s = PreferenceSearch(sides: [])
            var steps = 0
            while !s.isFinished {
                let before = s.remainingAtMost
                #expect(before >= 1)
                s.answer(options[rng % 4])
                rng = rng / 4 + seed * 7 + steps
                steps += 1
                #expect(s.remainingAtMost <= before - 1)
            }
            #expect(steps <= PreferenceSearch.maxComparisons)
            #expect(s.tone.allSatisfy { PreferenceSearch.range.contains($0) && $0 == $0.rounded() })
        }
    }

    @Test func firstStepIsAFullSixDecibels() {
        let s = PreferenceSearch(sides: [])
        #expect(s.current?.first == [0, 0, 0] && s.current?.second == [6, 0, 0])
        #expect(s.remainingAtMost == PreferenceSearch.maxComparisons)
    }

    @Test func skipOncePerControlNotOnChecks() {
        var s = PreferenceSearch(sides: [])
        #expect(s.canSkip)
        s.answer(.skip)  // bass set aside: mids come first
        #expect(s.current?.axis == 1 && s.canSkip)
        s.answer(.second)  // mids +6
        s.answer(.same)    // treble neutral
        #expect(s.current?.axis == 0 && s.current?.second == [6, 6, 0] && !s.canSkip)
        s.answer(.same)    // bass neutral
        s.answer(.same)    // mids: 6 kept
        #expect(s.current?.isCheck == true && !s.canSkip)
    }

    @Test func undoReplays() {
        var s = PreferenceSearch(sides: [false, true, false])
        s.answer(.second)
        let after1 = s
        s.answer(.first)
        s.undo()
        #expect(s == after1)
        s.undo()
        #expect(s == PreferenceSearch(sides: [false, true, false]))
        s.undo()
        #expect(s.answered == 0)
    }

    @Test func levelTrimsMatchTheQuieterSide() throws {
        let n = PEQFit.grid.count
        let t = PreferenceSearch.levelTrims(firstDB: Array(repeating: 2, count: n), secondDB: Array(repeating: 0, count: n))
        #expect(t.first == -2 && t.second == 0)
        // Weighted loudness, same vectors as Kotlin: a bass boost counts, sub-bass hardly does.
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: Self.url)) as? [String: Any])
        let level = try #require(json["loudness"] as? [[String: Any]])
        #expect(level.count >= 4)
        for v in level {
            let curve = try #require(v["curve"] as? [Double]), trims = try #require(v["trims"] as? [Double])
            #expect(abs(PreferenceSearch.loudness(curve) - (v["loudness"] as! Double)) < 1e-4, "\(v["name"] ?? "")")
            let u = PreferenceSearch.levelTrims(firstDB: curve, secondDB: Array(repeating: 0, count: n))
            #expect(u.first == trims[0] && u.second == trims[1], "\(v["name"] ?? "")")
        }
    }
}
