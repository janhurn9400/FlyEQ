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
        #expect(TransparencyGain.isSupported(chip: ChipInfo(name: "AB1571AM_Earbuds"), info: nil))
        for info: [UInt8]? in [nil, [0x09], [0x09, 0x80], [0x09, 0x45]] {
            #expect(!TransparencyGain.isSupported(chip: ChipInfo(name: "AB1562E"), info: info))
        }
        #expect(TransparencyGain.isSupported(chip: ChipInfo(name: "AB1562E"), info: [0x09, 0x81]))
        #expect(!TransparencyGain.forgetsLevel(chip: ChipInfo(name: "AB1571AM_Earbuds"), info: [0x09, 0x81]))
        #expect(!TransparencyGain.isSupported(chip: nil, info: [0x09, 0x81]))
        #expect(TransparencyGain.label(300) == "+3 dB")
        #expect(TransparencyGain.label(-600) == "-6 dB")
    }

    @Test func setsAForgottenLevelAgain() {
        #expect(TransparencyGain.toRestore(kept: 300, reads: 0, mode: .transparency) == 300)
        #expect(TransparencyGain.toRestore(kept: 300, reads: 300, mode: .transparency) == nil)
        #expect(TransparencyGain.toRestore(kept: 300, reads: nil, mode: .transparency) == nil)
        #expect(TransparencyGain.toRestore(kept: nil, reads: 300, mode: .transparency) == nil)
        #expect(TransparencyGain.toRestore(kept: 50, reads: 0, mode: .transparency) == nil)
        for mode in [NoiseControl.off, .anc, .adaptive, nil] {
            #expect(TransparencyGain.toRestore(kept: 300, reads: 0, mode: mode) == nil)
        }
    }

    @MainActor @Test func onTheMaxOnlyInTransparency() async throws {
        let (s, buds) = HeadsetColorTests.max(color: 7)
        buds.settings[9] = 3
        try await s.refresh()
        #expect(s.supportsTransparencyGain && s.forgetsTransparencyGain)
        try await s.setTransparencyGain(-300)
        #expect(s.transparencyGain == -300)
        #expect(buds.written.contains(hex("055a0700060e000fd4fe02")))
        // Switched to noise cancelling on the headphones, which the session has not heard yet: nothing goes out.
        buds.settings[9] = 2
        let before = buds.written.count
        await #expect(throws: BudsError.rejected) { try await s.setTransparencyGain(600) }
        #expect(!buds.written[before...].contains { $0[4] == 0x06 && $0[5] == 0x0E })
    }
}
