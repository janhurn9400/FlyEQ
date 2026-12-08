import Foundation
import Testing
@testable import RaceKit

/// Phase 5: export → import gives the same preset; broken and manipulated input is rejected or clamped.
@Suite struct SharedPresetTests {
    static let samples: [SharedPreset] = [
        SharedPreset(name: "Warm Vocals", author: "u/beispiel", base: 2, curve: .basic([2, 1, -1]), theme: 3),
        SharedPreset(name: "Bass Boost", base: nil, curve: .graphic([6, 6, 4, 0, 0, 0, 0, 0, -3, -3]), theme: 0),
        SharedPreset(name: "Präzise Höhen 🎧", base: 0, curve: .parametric([
            PEQBand(frequency: 120, gain: 4.5, q: 0.8), PEQBand(frequency: 3150, gain: -2.3, q: 2.25),
            PEQBand(frequency: 12000, gain: 1, q: 0.7),
        ]), theme: 7),
    ]

    @Test(arguments: samples) func linkRoundTrip(_ p: SharedPreset) throws {
        let url = try p.link()
        #expect(url.absoluteString.hasPrefix("flyeq://preset?d="))
        #expect(try SharedPreset(link: url) == p)
    }

    @Test(arguments: samples) func fileRoundTrip(_ p: SharedPreset) throws {
        #expect(try SharedPreset(fileData: p.fileData()) == p)
    }

    /// A long emoji name is cut between characters in the link (120 bytes), never inside one.
    @Test func longNameCutsBetweenCharacters() throws {
        let p = SharedPreset(name: String(repeating: "🎧", count: 40), base: nil, curve: .basic([1, 0, 0]))
        let back = try SharedPreset(link: p.link())
        #expect(back.name == String(repeating: "🎧", count: 30))
    }

    @Test func largestLinkStaysSmall() throws {
        let bands = (0..<10).map { PEQBand(frequency: 20 * pow(1000, Double($0) / 9), gain: -11.9, q: 9.99) }
        let p = SharedPreset(name: String(repeating: "W", count: 40), base: 4, curve: .parametric(bands), theme: 5)
        let url = try p.link().absoluteString
        #expect(url.count < 180)
    }

    @Test func rejectsTamperedLink() throws {
        var bytes = try Self.samples[0].binary()
        bytes[5] ^= 0x01
        #expect(throws: PresetError.checksum) { try SharedPreset(binary: bytes) }
        #expect(throws: PresetError.notAPreset) { try SharedPreset(link: URL(string: "flyeq://preset?d=%%%")!) }
        #expect(throws: PresetError.notAPreset) { try SharedPreset(link: URL(string: "https://example.com/preset?d=AAAA")!) }
    }

    @Test func rejectsWrongVersionAndCounts() throws {
        var bytes = try Self.samples[0].binary()
        bytes[0] = 3
        bytes[bytes.count - 1] = SharedPreset.crc8(Array(bytes.dropLast()))
        #expect(throws: PresetError.unsupportedVersion(3)) { try SharedPreset(binary: bytes) }
        let json = #"{"format":"flyeq-preset","version":1,"name":"x","mode":"graphic","gains":[1,2,3]}"#
        #expect(throws: PresetError.invalid("10-band needs 10 values, not 3")) { try SharedPreset(fileData: Data(json.utf8)) }
        let tooMany = #"{"format":"flyeq-preset","version":1,"name":"x","mode":"parametric","bands":[]}"#
        #expect(throws: PresetError.invalid("0 bands (1–10 allowed)")) { try SharedPreset(fileData: Data(tooMany.utf8)) }
        #expect(throws: PresetError.notAPreset) { try SharedPreset(fileData: Data("{}".utf8)) }
        let v2 = #"{"format":"flyeq-preset","version":2,"name":"x","mode":"basic","tone":[0,0,0]}"#
        #expect(throws: PresetError.unsupportedVersion(2)) { try SharedPreset(fileData: Data(v2.utf8)) }
    }

    @Test func clampsOutOfRangeValuesAndCleansNames() throws {
        let json = #"{"format":"flyeq-preset","version":1,"name":"  Loud\u0007 ","mode":"parametric","base":null,"bands":[{"frequency":5,"gain":40,"q":99}]}"#
        let p = try SharedPreset(fileData: Data(json.utf8))
        #expect(p.name == "Loud")
        #expect(p.base == nil)
        #expect(p.curve == .parametric([PEQBand(frequency: 20, gain: 12, q: 10)]))
        let basic = #"{"format":"flyeq-preset","version":1,"name":"b","mode":"basic","tone":[9,-9,3]}"#
        #expect(try SharedPreset(fileData: Data(basic.utf8)).curve == .basic([6, -6, 3]))
    }

    @Test func rawRaceBytesHaveNoPlaceInTheFormat() throws {
        // Extra fields (e.g. someone adding "race": "05 5A …") are ignored; only parameters are read.
        let json = #"{"format":"flyeq-preset","version":1,"name":"x","mode":"basic","tone":[0,0,0],"race":"055a0600000a0100"}"#
        let p = try SharedPreset(fileData: Data(json.utf8))
        #expect(p.curve == .basic([0, 0, 0]))
        #expect(!String(decoding: try p.fileData(), as: UTF8.self).contains("race"))
    }

    @Test func otherChipIsFlagged() throws {
        let json = #"{"format":"flyeq-preset","version":1,"chip":"AB1562","name":"x","mode":"basic","tone":[0,0,0]}"#
        #expect(try SharedPreset(fileData: Data(json.utf8)).matchesChip == false)
    }

    /// The same links as the Android port (shared/fixtures/shared-presets.json, checked by both test suites).
    @Test func matchesAndroidVectors() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "shared/fixtures/shared-presets.json"))
        let fx = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        for v in fx["presets"] as! [[String: Any]] {
            let file = try JSONSerialization.data(withJSONObject: v["file"]!)
            let link = v["link"] as! String
            let p = try SharedPreset(fileData: file)
            #expect(try p.link().absoluteString == link)
            #expect(try SharedPreset(link: URL(string: link)!) == p)
        }
        let lib = fx["library"] as! [String: Any]
        let l = try PresetLibrary(fileData: JSONSerialization.data(withJSONObject: lib["file"]!))
        #expect(try l.link().absoluteString == lib["link"] as! String)
        #expect(try PresetLibrary(link: URL(string: lib["link"] as! String)!) == l)
    }
}

/// "Transfer to another device" with Personal Tuning (shared/fixtures/shared-presets.json › libraryWithTuning).
struct LibraryTuningTests {
    static func vector() throws -> [String: Any] {
        let url = PresetGalleryTests.root.appending(path: "shared/fixtures/shared-presets.json")
        let fx = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try #require(fx["libraryWithTuning"] as? [String: Any])
    }

    @Test func fileAndLinkCarryTheTuning() throws {
        let v = try Self.vector()
        let l = try PresetLibrary(fileData: JSONSerialization.data(withJSONObject: try #require(v["file"])))
        let t = try #require(l.tuning)
        #expect(t.notHeard == [8000] && t.enabled && t.strength == 0.3 && t.left[0] == -62.5)
        let link = try l.link()
        #expect(link.absoluteString == v["link"] as? String)
        #expect(try PresetLibrary(link: link) == l)
        #expect(try PresetLibrary(fileData: l.fileData()) == l)
        // Without tuning the link stays version 1, readable by older apps.
        #expect(try PresetLibrary(presets: l.presets).binary().first == 1)
        #expect(try l.binary().first == 2)
    }

    @Test func rejectsBrokenTuning() throws {
        let l = try PresetLibrary(fileData: JSONSerialization.data(withJSONObject: try #require(try Self.vector()["file"])))
        var bad = l
        bad.tuning?.left = [-60]
        #expect(throws: PresetError.self) { try bad.binary() }
        bad = l
        bad.tuning?.strength = 2
        #expect(throws: PresetError.self) { try bad.fileData() }
        // A changed byte in the tuning block fails the CRC; a fixed-up CRC with an impossible flag is refused.
        var b = try l.binary()
        let flag = b.count - 1 - PresetLibrary.Tuning.binaryCount + 1
        b[flag] = 7
        #expect(throws: PresetError.self) { try PresetLibrary(binary: b) }
        b[b.count - 1] = SharedPreset.crc8(Array(b.dropLast()))
        #expect(throws: PresetError.self) { try PresetLibrary(binary: b) }
    }
}
