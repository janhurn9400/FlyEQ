import Foundation
import Testing
@testable import RaceKit

/// Natural-language EQ Tuner: plain-language wish -> structured intent. Graded vectors: shared/fixtures/eq-tuner.json
/// (the same cases the Kotlin tests use). The ungraded stress corpus (shared/fixtures/eq-tuner-eval.json) is run by
/// `printInterpretationsForReview` and read by a human — the engine interprets, the reviewer grades.
struct EQTunerTests {
    struct ExpectedEdit: Decodable {
        let target: String
        let direction: String
        let intensity: String?
        let gentle: Bool?
    }
    struct Case: Decodable {
        let text: String
        let mode: String?
        let baseContains: String?
        let presets: [String]?
        let base: String?
        let lowConfidence: Bool?
        let limitation: String?
        let edits: [ExpectedEdit]
        let holds: [String]?
        let asks: String?
    }
    struct Fixture: Decodable { let cases: [Case] }

    static func cases() throws -> [Case] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/eq-tuner.json").standardized
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).cases
    }

    @Test func everyFixtureSentence() throws {
        for c in try Self.cases() {
            let intent = EQTuner.parse(c.text, presets: c.presets ?? [])
            if c.presets != nil { #expect(intent.base == c.base, "base for: \(c.text)") }

            if let mode = c.mode { #expect(intent.mode.rawValue == mode, "mode for: \(c.text)") }
            if let lc = c.lowConfidence { #expect(intent.lowConfidence == lc, "lowConfidence for: \(c.text)") }
            if let lim = c.limitation {
                #expect(intent.limitation?.rawValue == lim,
                        "limitation '\(intent.limitation?.rawValue ?? "nil")' should be '\(lim)' for: \(c.text)")
            }
            if let base = c.baseContains {
                #expect(intent.base?.lowercased().contains(base.lowercased()) ?? false,
                        "base '\(intent.base ?? "nil")' should contain '\(base)' for: \(c.text)")
            }

            if let asks = c.asks { #expect(intent.asksDirection?.rawValue == asks, "asks for: \(c.text)") }

            // The set of (target, direction) must match exactly.
            let got = Set(intent.edits.map { "\($0.target.rawValue):\($0.direction.rawValue)" })
            let want = Set(c.edits.map { "\($0.target):\($0.direction)" })
            #expect(got == want, "edits for: \(c.text) — got \(got.sorted()), want \(want.sorted())")

            // Holds ("keep the bass") are checked where the fixture pins them.
            if let wantHolds = c.holds {
                let gotHolds = Set(intent.holds.map { $0.target.rawValue })
                #expect(gotHolds == Set(wantHolds),
                        "holds for: \(c.text) — got \(gotHolds.sorted()), want \(Set(wantHolds).sorted())")
            }

            // intensity / gentle are checked only where the fixture pins them.
            for e in c.edits {
                guard let edit = intent.edits.first(where: { $0.target.rawValue == e.target }) else { continue }
                if let intensity = e.intensity {
                    #expect(edit.intensity.rawValue == intensity, "intensity of \(e.target) for: \(c.text)")
                }
                if let gentle = e.gentle { #expect(edit.gentle == gentle, "gentle of \(e.target) for: \(c.text)") }
            }
        }
    }

    /// The answer to "more or less?" completes the wish, and only then.
    @Test func anAssumedDirectionAnswersTheQuestion() {
        let wish = "a subtle change to the bass"
        #expect(EQTuner.parse(wish).edits.isEmpty)
        let less = EQTuner.parse(wish, assuming: .reduce).edits
        #expect(less.map(\.target) == [.bass] && less.first?.direction == .reduce && less.first?.intensity == .subtle)
        #expect(EQTuner.parse("more bass", assuming: .reduce).edits.first?.direction == .boost)
    }

    /// "a bit" and "more" are highlighted too, not only "bass".
    @Test func amountAndDirectionAreHighlighted() {
        let text = Array("i would like a bit more bass")
        let edit = EQTuner.parse(String(text)).edits[0]
        let words = (edit.cues + [edit.span!]).map { String(text[$0.start..<($0.start + $0.length)]) }
        #expect(words == ["a bit", "more", "bass"])
    }

    /// Whole words, and the "less" in front of a word that already means less.
    @Test func wholeWordsAreHighlighted() {
        let text = Array("a bit more bass, less harsh S sounds and a bitt less vocals")
        let words = EQTuner.parse(String(text)).edits.map { e in
            (e.cues + [e.span!]).map { String(text[$0.start..<($0.start + $0.length)]) }
        }
        #expect(words == [["a bit", "more", "bass"], ["less", "harsh S sounds"], ["a bitt", "less", "vocals"]])
    }

    /// Spans must point back at real substrings of the input, so the UI can highlight them.
    @Test func spansPointAtRealSubstrings() {
        let text = "die Vocals sind mir zu schrill, vor allem das S"
        let chars = Array(text)
        for edit in EQTuner.parse(text).edits {
            guard let span = edit.span else { continue }
            #expect(span.start >= 0 && span.start + span.length <= chars.count, "span in range for \(edit.target)")
        }
    }

    /// Intent → suggested curve: one band per edit, placed at the target frequency, signed by direction, scaled by
    /// intensity. A low-confidence / limitation wish yields no bands.
    @Test func suggestedBandsCarryTargetFrequencyAndSignedGain() {
        let intent = EQTuner.parse("die Vocals sind mir zu schrill, vor allem das S")
        let bands = intent.suggestedBands
        #expect(!bands.isEmpty && bands.count == intent.edits.count)
        for (e, b) in zip(intent.edits, bands) {
            #expect(b.frequency == e.target.centerHz, "band at target centre for \(e.target)")
            #expect((b.gain < 0) == (e.direction == .reduce), "gain sign matches direction for \(e.target)")
        }
        #expect(EQTuner.parse("viel zu basslastig").edits.first?.gainDB == -4.7)     // strong reduce, broad bass band scaled down
        #expect(EQTuner.parse("etwas mehr Wärme").edits.first?.gainDB == 2.0)        // subtle boost, broad warmth band scaled down
        #expect(EQTuner.parse("die Bühne ist zu klein").suggestedBands.isEmpty)      // limitation → no bands
        #expect(EQTuner.parse("klingt billig und komisch").suggestedBands.isEmpty)   // low-confidence → no bands
    }

    /// Not a pass/fail test: it runs the ungraded corpus through the engine and prints each interpretation for
    /// a human to grade. Run with: swift test --filter printInterpretationsForReview
    @Test func printInterpretationsForReview() throws {
        struct Corpus: Decodable { let sentences: [String] }
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/eq-tuner-eval.json").standardized
        let sentences = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: url)).sentences

        print("\n===== EQ TUNER INTERPRETATIONS (\(sentences.count) sentences) =====")
        for (i, s) in sentences.enumerated() {
            let intent = EQTuner.parse(s)
            var line = String(format: "%3d. ", i + 1) + "\"\(s)\"  =>  "
            if intent.lowConfidence {
                line += "LOW-CONF (asks to clarify)"
            } else {
                var parts: [String] = []
                if intent.mode == .build { parts.append("build base=\(intent.base ?? "?")") }
                let edits = intent.edits.map { e -> String in
                    "\(e.target.rawValue) \(e.direction.rawValue) \(e.intensity.rawValue)\(e.gentle ? " gentle" : "")"
                }
                parts.append(edits.joined(separator: ", "))
                line += parts.joined(separator: " | ")
            }
            print(line)
        }
        print("===== END =====\n")
    }

    /// Large-scale stability check: ~1000 sentences built from atoms whose descriptor IS the ground truth, wrapped
    /// in casual/technical/DE/EN templates — including the maintainer's lowercase, filler-heavy style ("vlt",
    /// "mach mal", "wär nice"). The engine interprets; this counts how often it recovers the intended target+
    /// direction and FAILS the build on any confident contradiction (wrong direction). No hand-grading.
    @Test func thousandSentenceStress() {
        // Forced-direction quality words: the word fixes the edit, templates cannot flip it.
        let adj: [(String, String)] = [
            ("dumpf","air:boost"),("muffled","air:boost"),("dull","air:boost"),("muffig","air:boost"),
            ("matschig","mud:reduce"),("muddy","mud:reduce"),("nasal","nasal:reduce"),
            ("topfig","boxy:reduce"),("boxy","boxy:reduce"),
            ("schrill","harsh:reduce"),("harsch","harsh:reduce"),
            ("harsh","harsh:reduce"),("spitz","harsh:reduce"),("dünn","bass:boost"),
            ("thin","bass:boost"),("kraftlos","bass:boost"),("boomy","boom:reduce"),("grell","air:reduce"),
        ]
        let adjT = ["%@","irgendwie %@","klingt %@","hört sich %@ an","alles %@","mir zu %@","voll %@",
                    "ziemlich %@","bisschen %@","sehr %@","das klingt total %@","etwas %@","so %@",
                    "viel zu %@","a bit %@","sounds %@","too %@","kinda %@","really %@","way too %@"]
        let verb: [(String, String)] = [("dröhnt","boom:reduce"),("wummert","boom:reduce"),
                                        ("brummt","boom:reduce"),("zischelt","sibilance:reduce")]
        let verbT = ["%@","es %@","alles %@","das %@ total","irgendwas %@","der ton %@"]
        let dir: [(String, String)] = [
            ("mehr bass","bass:boost"),("zu viel bass","bass:reduce"),("weniger bass","bass:reduce"),
            ("zu wenig bass","bass:boost"),("mehr tiefbass","bass:boost"),("mehr sub-bass","bass:boost"),
            ("mehr höhen","air:boost"),("weniger höhen","air:reduce"),("zu viel höhen","air:reduce"),
            ("mehr wärme","warmth:boost"),("more bass","bass:boost"),("less treble","air:reduce"),
            ("too much bass","bass:reduce"),("more treble","air:boost"),("mehr präsenz","presence:boost"),
        ]
        let dirT = ["%@","%@ bitte","mach %@","kannst du %@ machen","ich hätte gern %@","vlt %@",
                    "bitte %@","%@ wär nice","gib mir %@","ich will %@","könntest du %@","hätte gern %@"]

        var data: [(String, Set<String>)] = []
        for (a, t) in adj { for tm in adjT { data.append((tm.replacingOccurrences(of: "%@", with: a), [t])) } }
        for (v, t) in verb { for tm in verbT { data.append((tm.replacingOccurrences(of: "%@", with: v), [t])) } }
        for (d, t) in dir { for tm in dirT { data.append((tm.replacingOccurrences(of: "%@", with: d), [t])) } }

        // Two-clause combos (different targets) to exercise clause scoping, filling up to ~1000.
        let middles = [" und ", ", aber ", " und außerdem ", " und dazu "]
        combo: for (d, dt) in dir {
            let dTarget = dt.components(separatedBy: ":")[0]
            for (a, at) in adj where at.components(separatedBy: ":")[0] != dTarget {
                for m in middles {
                    data.append((d + m + a, [dt, at]))
                    if data.count >= 1000 { break combo }
                }
            }
        }

        func fmt(_ g: [String: String]) -> String { g.map { "\($0):\($1)" }.sorted().joined(separator: ", ") }

        var exact = 0, extra = 0, missed = 0, partial = 0, wrong = 0
        var wrongEx: [String] = [], partialEx: [String] = [], extraEx: [String] = []
        for (s, expected) in data {
            var got: [String: String] = [:]
            for e in EQTuner.parse(s).edits { got[e.target.rawValue] = e.direction.rawValue }
            var wrongDir = false, allHit = true
            for exp in expected {
                let p = exp.components(separatedBy: ":"); let t = p[0], d = p[1]
                if let g = got[t] { if g != d { wrongDir = true } } else { allHit = false }
            }
            let expectedTargets = Set(expected.map { $0.components(separatedBy: ":")[0] })
            let hasExtra = !Set(got.keys).subtracting(expectedTargets).isEmpty
            if wrongDir {
                wrong += 1
                if wrongEx.count < 25 { wrongEx.append("\"\(s)\" => \(fmt(got)) [want \(expected.sorted())]") }
            } else if allHit && !hasExtra {
                exact += 1
            } else if allHit {
                extra += 1
                if extraEx.count < 25 { extraEx.append("\"\(s)\" => \(fmt(got)) [want \(expected.sorted())]") }
            } else if got.isEmpty {
                missed += 1
            } else {
                partial += 1
                if partialEx.count < 25 { partialEx.append("\"\(s)\" => \(fmt(got)) [want \(expected.sorted())]") }
            }
        }

        let n = data.count
        func pct(_ x: Int) -> String { String(format: "%.1f%%", 100.0 * Double(x) / Double(n)) }
        print("\n===== 1000-SENTENCE STRESS (\(n) generated) =====")
        print("exact   : \(exact)  (\(pct(exact)))")
        print("extra   : \(extra)  (\(pct(extra)))  — intended edits found, plus an extra target")
        print("partial : \(partial)  (\(pct(partial)))  — some intended edit missing")
        print("missed  : \(missed)  (\(pct(missed)))  — low-conf on a known descriptor")
        print("WRONG   : \(wrong)  (\(pct(wrong)))  — confident wrong DIRECTION (must be 0)")
        if !wrongEx.isEmpty { print("-- WRONG examples --"); wrongEx.forEach { print("  " + $0) } }
        if !partialEx.isEmpty { print("-- partial examples --"); partialEx.forEach { print("  " + $0) } }
        if !extraEx.isEmpty { print("-- extra examples --"); extraEx.forEach { print("  " + $0) } }
        print("===== END 1000 =====\n")

        #expect(wrong == 0, "confident wrong-direction interpretations: \(wrong)")
    }
}
