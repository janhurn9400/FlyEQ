import Foundation
import Testing
@testable import RaceKit

/// Where a shared preset was made, same vectors as the Kotlin tests (shared/fixtures/preset-origin.json).
struct PresetOriginTests {
    static func fixture() throws -> [String: Any] {
        let data = try Data(contentsOf: PresetGalleryTests.root.appending(path: "shared/fixtures/preset-origin.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static var stock: [EQPreset: StockCurve] {
        Dictionary(uniqueKeysWithValues: (0..<5).map { (EQPreset(rawValue: UInt8($0))!, StockTuningTests.curve($0)) })
    }

    @Test func fingerprintsOfTheRealTunings() throws {
        let prints = try #require(try Self.fixture()["fingerprints"] as? [String: String])
        for i in 0..<5 {
            #expect(String(format: "%08x", StockTuningTests.curve(i).fingerprint) == prints["\(i)"], "preset \(i)")
        }
    }

    @Test func fileAndLinkCarryTheOrigin() throws {
        for v in try #require(try Self.fixture()["presets"] as? [[String: Any]]) {
            let p = try SharedPreset(fileData: JSONSerialization.data(withJSONObject: try #require(v["file"])))
            let link = try #require(v["link"] as? String)
            #expect(p.origin != nil)
            #expect(try p.link().absoluteString == link)
            #expect(try SharedPreset(link: URL(string: link)!) == p)
            #expect(try SharedPreset(fileData: p.fileData()) == p)
        }
    }

    @Test func comparesWithTheUsersTuning() throws {
        let f = try Self.fixture()
        let presets = try #require(f["presets"] as? [[String: Any]])
        func preset(_ i: Int) throws -> SharedPreset {
            try SharedPreset(fileData: JSONSerialization.data(withJSONObject: try #require(presets[i]["file"])))
        }
        let made = try preset(0)
        #expect(made.tuningMatch(stock: Self.stock) == .same)
        var other = made
        other.origin?.tuning = UInt32(try #require(f["match"] as? [String: Any])["other"] as! String, radix: 16)
        #expect(other.tuningMatch(stock: Self.stock) == .different)
        #expect(made.tuningMatch(stock: [:]) == .unknown)
        #expect(try preset(1).tuningMatch(stock: Self.stock) == .unknown)  // no fingerprint
        #expect(try preset(2).tuningMatch(stock: Self.stock) == .flat)
        #expect(try preset(2).origin?.tuning == nil)
    }

    @Test func filtersByModelOrTuning() throws {
        let f = try Self.fixture()
        let presets = try #require(f["presets"] as? [[String: Any]])
        let model = try #require(f["match"] as? [String: Any])["model"] as? String
        let made = try SharedPreset(fileData: JSONSerialization.data(withJSONObject: try #require(presets[0]["file"])))
        #expect(made.origin?.model == model)
        // Same model counts even before the user's tuning is read; same tuning counts without a picked model.
        #expect(made.isMade(forModel: model, stock: [:]))
        #expect(made.isMade(forModel: nil, stock: Self.stock))
        #expect(!made.isMade(forModel: "tb-pro3-v6", stock: [:]))
        var other = made
        other.origin?.tuning = UInt32(try #require(f["match"] as? [String: Any])["other"] as! String, radix: 16)
        #expect(!other.isMade(forModel: "tb-pro3-v6", stock: Self.stock))
        // Model ids are cleaned, not checked against the table.
        let odd = SharedPreset(name: "x", base: nil, curve: .basic([0, 0, 0]), origin: .init(device: "B", model: " TB-Pro9 X!", tuning: nil))
        #expect(try odd.validated().origin?.model == "tb-pro9x")
    }

    @Test func withoutOriginOlderAppsStillReadIt() throws {
        let p = SharedPreset(name: "x", base: 0, curve: .basic([1, 0, 0]))
        #expect(try p.binary().first == 1)
        // An empty device name is no origin.
        let empty = SharedPreset(name: "x", base: 0, curve: .basic([1, 0, 0]), origin: .init(device: "  ", tuning: 5))
        #expect(try empty.validated().origin == nil)
        // A broken fingerprint in a file loses only the comparison.
        let json = #"{"format":"flyeq-preset","version":1,"name":"x","mode":"basic","tone":[0,0,0],"base":0,"device":"Buds","tuning":"zz"}"#
        let q = try SharedPreset(fileData: Data(json.utf8))
        #expect(q.origin == .init(device: "Buds", tuning: nil))
    }
}
