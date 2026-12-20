import Foundation
import Testing
@testable import RaceKit

/// Bluetrum read-only decoding (Pro 3 SE / XiaoBai, issue #11). Vectors: shared/fixtures/bluetrum-reads.json.
/// Ported from AirReps Studio and checked against the documented bytes; not verified on real Bluetrum buds.
struct BluetrumTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/bluetrum-reads.json").standardized
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try #require(root["bluetrum"] as? [String: Any])
    }

    static let bytes = AudioLinkTests.bytes

    @Test func guardAllowsOnlyTheFourQueries() throws {
        let f = try Self.fixture()
        for frame in f["allowedFrames"] as! [String] { #expect(Bluetrum.Guard.check(Self.bytes(frame)), "\(frame)") }
        for frame in f["blockedFrames"] as! [String] { #expect(!Bluetrum.Guard.check(Self.bytes(frame)), "\(frame)") }
        #expect(Bluetrum.Read.allCases.map(\.frame).allSatisfy(Bluetrum.Guard.check))
    }

    @Test func guardAllowsTheApprovedAncWrites() throws {
        let writes = try #require(Self.fixture()["allowedWrites"] as? [String: Any])
        for (name, mode): (String, Bluetrum.AncMode) in [("off", .off), ("anc", .anc), ("transparency", .transparency)] {
            let expected = Self.bytes(writes[name] as! String)
            #expect(Bluetrum.ancFrame(mode) == expected, "\(name): bytes + CRC match the fixture")
            #expect(Bluetrum.Guard.check(expected), "\(name): the guard allows it")
        }
        // Any other ANC frame (here: channel 0) is not on the allowlist.
        #expect(!Bluetrum.Guard.check(Self.bytes("414e43000b0000000000000000000000")))
    }

    @Test func parsesAncAck() {
        #expect(Bluetrum.parseAncAck([0x59, 0x00, 0x00, 0xA7]) == 0)
        #expect(Bluetrum.parseAncAck([0x59, 0x00, 0x01, 0xA6]) == 1)
        #expect(Bluetrum.parseAncAck([0x59, 0x00, 0x02, 0xA5]) == 2)
        #expect(Bluetrum.parseAncAck([0x59, 0x00, 0x00, 0x00]) == nil) // wrong checksum
        #expect(Bluetrum.parseAncAck([0x41, 0x00, 0x00, 0xA7]) == nil) // the EQ 'A' ack, not an ANC 'Y' ack
        #expect(Bluetrum.parseAncAck([0x59, 0x00]) == nil)             // too short
    }

    @Test func queriesAreTheDocumentedAscii() {
        #expect(Bluetrum.Read.eqCaps.frame == Array("EQ?#".utf8))
        #expect(Bluetrum.Read.ancMode.frame == Array("ANC?".utf8))
        #expect(Bluetrum.Read.drcCaps.frame == Array("DR?#".utf8))
        #expect(Bluetrum.Read.aec.frame == Array("aec?".utf8))
    }

    @Test func fotMagicIsNeverAllowed() {
        #expect(!Bluetrum.Guard.check(Bluetrum.fotAuthMagic))
    }

    @Test func crcMatchesTheDocumentedReplies() throws {
        let f = try Self.fixture()
        #expect(Bluetrum.verifyCrc16(Self.bytes((f["eq"] as! [String: Any])["stream"] as! String)))
        #expect(Bluetrum.verifyCrc16(Self.bytes((f["drc"] as! [String: Any])["stream"] as! String)))
        // A flipped byte must fail the check.
        var bad = Self.bytes((f["eq"] as! [String: Any])["stream"] as! String); bad[6] ^= 0xFF
        #expect(!Bluetrum.verifyCrc16(bad))
    }

    @Test func parsesEqCaps() throws {
        let eq = try #require(Self.fixture()["eq"] as? [String: Any])
        let caps = try #require(Bluetrum.parseEqCaps(Self.bytes(eq["stream"] as! String)))
        #expect(caps.maxBands == eq["maxBands"] as? Int)
        #expect(caps.ancEqSupported == eq["ancEqSupported"] as? Bool)
        #expect(caps.protocolVersion == eq["protocolVersion"] as? Int)
    }

    @Test func parsesDrcCaps() throws {
        let drc = try #require(Self.fixture()["drc"] as? [String: Any])
        let caps = try #require(Bluetrum.parseDrcCaps(Self.bytes(drc["stream"] as! String)))
        #expect(caps.bands == drc["bands"] as? Int)
        #expect(caps.protocolVersion == drc["protocolVersion"] as? Int)
    }

    @Test func detectsAncPresence() throws {
        let anc = try #require(Self.fixture()["anc"] as? [String: Any])
        #expect(Bluetrum.ancPresent(Self.bytes(anc["stream"] as! String)))
        #expect(!Bluetrum.ancPresent([0x00, 0x00, 0x00, 0x00]))
    }

    @Test func parsesAec() throws {
        let aec = try #require(Self.fixture()["aec"] as? [String: Any])
        let a = try #require(Bluetrum.parseAec(Self.bytes(aec["stream"] as! String)))
        #expect(a.micAnalogGain == aec["micAnalogGain"] as? Int)
        #expect(a.micDigitalGain == aec["micDigitalGain"] as? Int)
        #expect(a.micPostGain == aec["micPostGain"] as? Int)
    }
}
