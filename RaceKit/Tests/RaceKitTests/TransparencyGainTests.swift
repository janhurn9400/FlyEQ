import Foundation
import Testing
@testable import RaceKit

/// Transparency level, same vectors as the Kotlin tests (shared/fixtures/transparency-gain.json, real AB1571AM frames).
struct TransparencyGainTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/transparency-gain.json").standardized
        return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    static let bytes = AudioLinkTests.bytes

    @Test func framesMatchTheCLI() throws {
        let f = try Self.fixture()
        for c in try #require(f["set"] as? [[String: Any]]) {
            #expect(TransparencyGain.setFrame(c["gain"] as! Int) == Self.bytes(c["frame"] as! String))
        }
        #expect(TransparencyGain.readFrame() == Self.bytes(f["read"] as! String))
    }

    @Test func guardAllowsOnlyTheRange() throws {
        let f = try Self.fixture()
        #expect(OutgoingGuard.check(TransparencyGain.readFrame()).allowed)
        for g in try #require(f["allowed"] as? [Int]) {
            #expect(OutgoingGuard.check(TransparencyGain.setFrame(g)).allowed, "\(g)")
        }
        for g in try #require(f["refused"] as? [Int]) {
            #expect(!OutgoingGuard.check(TransparencyGain.setFrame(g)).allowed, "\(g)")
        }
        for h in try #require(f["refusedPayloads"] as? [String]) {
            let frame = RaceFrame.encode(type: .command, id: TransparencyGain.ancID, payload: Self.bytes(h))
            #expect(!OutgoingGuard.check(frame).allowed, "\(h)")
        }
        // The EQ selection read stays allowed; other 0x0901 modules do not.
        #expect(OutgoingGuard.check(RaceFrame.encode(type: .command, id: RaceID.eqCurrent, payload: [0, 0])).allowed)
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: RaceID.eqCurrent, payload: [0x0B, 0])).allowed)
    }

    @Test func parsesAnswers() throws {
        let f = try Self.fixture()
        for c in try #require(f["readAnswers"] as? [[String: Any]]) {
            #expect(TransparencyGain.parseRead(Self.bytes(c["payload"] as! String)) == c["expect"] as? Int, "\(c["name"]!)")
        }
        for c in try #require(f["setAnswers"] as? [[String: Any]]) {
            #expect(TransparencyGain.parseSetAnswer(Self.bytes(c["payload"] as! String)) == c["expect"] as? Int, "\(c["name"]!)")
        }
    }

    @Test func supportedChips() {
        #expect(TransparencyGain.isSupported(chip: ChipInfo(name: "AB1571AM_Earbuds")))
        #expect(!TransparencyGain.isSupported(chip: ChipInfo(name: "AB1562E")))
        #expect(!TransparencyGain.isSupported(chip: nil))
        #expect(TransparencyGain.label(300) == "+3 dB")
        #expect(TransparencyGain.label(-600) == "-6 dB")
    }
}
