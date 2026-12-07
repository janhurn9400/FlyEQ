import Foundation
import Testing
@testable import RaceKit

/// "Best match" in the gallery, same vectors as the Kotlin tests (shared/fixtures/sound-match.json), plus the
/// factory tunings of the real buds.
struct SoundMatchTests {
    static func fixture() throws -> [String: Any] {
        let data = try Data(contentsOf: PresetGalleryTests.root.appending(path: "shared/fixtures/sound-match.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func frequenciesAndDistances() throws {
        let f = try Self.fixture()
        let fr = try #require(f["frequencies"] as? [String: Double])
        #expect(SoundMatch.frequencies.count == Int(fr["count"]!))
        #expect(abs(SoundMatch.frequencies[0] - fr["first"]!) < 1e-9)
        #expect(abs(SoundMatch.frequencies[9] - fr["tenth"]!) < 1e-6)
        #expect(abs(SoundMatch.frequencies.last! - fr["last"]!) < 1e-6)
        #expect(SoundMatch.close == f["close"] as? Double)
        for d in try #require(f["distances"] as? [[String: Any]]) {
            let a = try #require(d["a"] as? [Double]), b = try #require(d["b"] as? [Double])
            let expect = try #require(d["expect"] as? Double)
            #expect(abs(SoundMatch.distance(a, b) - expect) < 1e-5, "\(d["name"] ?? "")")
        }
    }

    @Test func ranksGallery() throws {
        let f = try Self.fixture()
        let r = try #require(f["ranking"] as? [String: Any])
        let g = try PresetGallery(data: PresetGalleryTests.data(try PresetGalleryTests.fixture()["index"]))
        #expect(g.ranked(by: try #require(r["distances"] as? [String: Double])).map(\.id) == r["expect"] as? [String])
    }

    @Test func comparesWhatIsHeard() {
        let stock = Dictionary(uniqueKeysWithValues: (0..<5).map { (EQPreset(rawValue: UInt8($0))!, StockTuningTests.curve($0)) })
        let bass = [PEQBand(frequency: 100, gain: 5, q: 0.8)]
        let a = SoundMatch.Sound(bands: bass, base: .slEQ)
        // The same EQ is the same sound; on another base it is not, once the factory tunings are known.
        #expect(SoundMatch.distance(a, a, stock: stock)! < 1e-9)
        let other = SoundMatch.distance(a, SoundMatch.Sound(bands: bass, base: .ultraBass), stock: stock)!
        #expect(other > 0.5)
        // Without them only the same base compares, by the bands alone.
        #expect(SoundMatch.distance(a, SoundMatch.Sound(bands: bass, base: .ultraBass), stock: [:]) == nil)
        #expect(SoundMatch.distance(a, SoundMatch.Sound(bands: [], base: .slEQ), stock: [:])! > 1)
        // A flat EQ (no base) is its bands alone and compares with anything known.
        #expect(SoundMatch.distance(SoundMatch.Sound(bands: bass, base: nil), a, stock: stock) != nil)
    }
}
