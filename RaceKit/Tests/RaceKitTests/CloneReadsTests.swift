import Foundation
import Testing
@testable import RaceKit

/// Huilian and HR read-only decoding, same vectors as android/race (shared/fixtures/clone-reads.json).
struct CloneReadsTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/clone-reads.json").standardized
        return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    static let bytes = AudioLinkTests.bytes

    static func expect(_ level: CloneBatteryLevel, _ pct: Any?, _ charging: Any?, _ note: String) {
        let p = pct as? Int
        #expect(level.percent == p, "\(note) percent")
        if p != nil { #expect(level.charging == (charging as? Bool ?? false), "\(note) charging") }
    }

    @Test func huilianGuardAllowsOnlyTheFourReads() throws {
        let h = try #require(Self.fixture()["huilian"] as? [String: Any])
        for f in h["allowedFrames"] as! [String] { #expect(Huilian.Guard.check(Self.bytes(f)), "\(f)") }
        for f in h["blockedFrames"] as! [String] { #expect(!Huilian.Guard.check(Self.bytes(f)), "\(f)") }
        #expect(Huilian.Read.allCases.map(\.frame).allSatisfy(Huilian.Guard.check))
    }

    @Test func huilianAllowsApprovedNoiseWrites() throws {
        let h = try #require(Self.fixture()["huilian"] as? [String: Any])
        let w = try #require(h["allowedWrites"] as? [String: Any])
        for (name, mode): (String, Huilian.NoiseSet) in
            [("windNoise", .windNoise), ("anc", .anc), ("transparency", .transparency), ("adaptive", .adaptive)] {
            let expected = Self.bytes(w[name] as! String)
            #expect(mode.frame == expected, "\(name)")
            #expect(Huilian.Guard.check(expected), "\(name)")
        }
        // Handshake frame: C0 01 3D + 61 random bytes = 64 bytes; the guard allows it by structure.
        let hs = Huilian.handshakeFrame()
        #expect(hs.count == 64 && Array(hs[0 ..< 3]) == Self.bytes(w["handshakePrefix"] as! String))
        #expect(Huilian.Guard.check(hs))
        // A wrong noise code, or the handshake prefix alone, stays blocked.
        #expect(!Huilian.Guard.check(Self.bytes("C0690104")))
        #expect(!Huilian.Guard.check(Self.bytes("C0013D")))
    }

    @Test func huilianReplies() throws {
        let h = try #require(Self.fixture()["huilian"] as? [String: Any])
        for r in h["replies"] as! [[String: Any]] {
            var reader = Huilian.ReplyReader()
            let payload = reader.feed(Self.bytes(r["stream"] as! String), cmd: UInt8(r["cmd"] as! Int))
            #expect(payload == (r["payload"] as? String).map(Self.bytes), "\(r)")
            if let text = r["text"] as? String { #expect(payload.flatMap(Huilian.text) == text) }
        }
    }

    @Test func huilianBatteryAndNoise() throws {
        let h = try #require(Self.fixture()["huilian"] as? [String: Any])
        for b in h["battery"] as! [[String: Any]] {
            let p = b["payload"] as! String
            let d = try #require(Huilian.battery(Self.bytes(p)))
            Self.expect(d.left, b["left"], b["leftCharging"], "\(p) left")
            Self.expect(d.right, b["right"], b["rightCharging"], "\(p) right")
            Self.expect(d.case, b["case"], b["caseCharging"], "\(p) case")
        }
        #expect(Huilian.battery([1, 2]) == nil)
        for a in h["anc"] as! [[String: Any]] {
            #expect(Huilian.noiseMode([UInt8(a["byte"] as! Int)])?.rawValue == a["mode"] as? String, "\(a)")
        }
    }

    @Test func huilianRecognition() {
        let spp = "00001101-0000-1000-8000-00805F9B34FB"
        #expect(Huilian.looksLikeHuilian(uuids: ["1101", Huilian.aapUUID, "110B"]))
        #expect(Huilian.canProbe(uuids: [spp, "110B"]))
        #expect(!Huilian.looksLikeHuilian(uuids: [spp, "110B"]))
        #expect(!Huilian.canProbe(uuids: [spp, "00000000-0000-0000-0099-AABBCCDDEEFF"]))
        #expect(!Huilian.canProbe(uuids: ["110B", "111E"]))
    }

    @Test func hrGuardAndAnswers() throws {
        let hr = try #require(Self.fixture()["hr"] as? [String: Any])
        #expect(HRBuild.readStatus == Self.bytes(hr["readStatus"] as! String))
        #expect(HRBuild.Guard.check(HRBuild.readStatus))
        for f in hr["blockedFrames"] as! [String] { #expect(!HRBuild.Guard.check(Self.bytes(f)), "\(f)") }
        for a in hr["answers"] as! [[String: Any]] {
            let keys = HRBuild.parse(a["text"] as! String)
            #expect(keys == a["keys"] as! [String: String])
            let s = HRBuild.Status(keys)
            #expect(s.isHR == a["isHR"] as! Bool)
            #expect(s.version == a["version"] as? String)
            #expect(s.hasNoiseSelection == a["ancSelection"] as? Bool)
            #expect(s.noiseMode?.rawValue == a["anc"] as? String)
            #expect(s.eqPreset == a["eqPreset"] as? Int)
        }
    }

    @Test func hrAllowsApprovedNoiseWrites() throws {
        let hr = try #require(Self.fixture()["hr"] as? [String: Any])
        #expect(HRBuild.readNoise == Self.bytes(hr["readNoise"] as! String))
        #expect(HRBuild.Guard.check(HRBuild.readNoise))
        let w = try #require(hr["allowedWrites"] as? [String: Any])
        for (name, mode): (String, HRBuild.NoiseSet) in
            [("anc", .anc), ("off", .off), ("transparency", .transparency), ("adaptive", .adaptive)] {
            let expected = Self.bytes(w[name] as! String)
            #expect(mode.frame == expected, "\(name)")
            #expect(HRBuild.Guard.check(expected), "\(name)")
        }
        // A sound-preset write (AT+CH=0) is not on the allowlist.
        #expect(!HRBuild.Guard.check(Self.bytes("41542B43483D300D0A")))
    }

    @Test func hrBatteryNoiseEq() throws {
        let hr = try #require(Self.fixture()["hr"] as? [String: Any])
        for b in hr["battery"] as! [[String: Any]] {
            let raw = b["raw"] as! String
            let d = HRBuild.battery(raw)
            let c = b["charging"] as! [String: Any]
            Self.expect(d.left, b["left"], c["left"], "\(raw) left")
            Self.expect(d.right, b["right"], c["right"], "\(raw) right")
            Self.expect(d.case, b["case"], c["case"], "\(raw) case")
        }
        for a in hr["anc"] as! [[String: Any]] {
            #expect(HRBuild.noiseMode(a["code"] as! Int)?.rawValue == a["mode"] as? String)
        }
        for e in hr["eq"] as! [[String: Any]] {
            #expect(HRBuild.eqPreset(e["raw"] as! String) == e["preset"] as! Int, "\(e)")
        }
        #expect(HRBuild.mightBeHR(chipName: "AB1562AE") && !HRBuild.mightBeHR(chipName: "AB1571AM"))
    }
}
