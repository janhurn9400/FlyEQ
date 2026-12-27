import Foundation
import Testing
@testable import RaceKit

/// BES2600 read-only decoding (HBluetooth, issue #13). Vectors: shared/fixtures/bes-reads.json.
/// Everything here is checked against the documented bytes; none of it is verified on real BES buds.
struct BESReadsTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/bes-reads.json").standardized
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try #require(root["bes"] as? [String: Any])
    }

    static let bytes = AudioLinkTests.bytes

    @Test func guardAllowsOnlyTheFiveGetters() throws {
        let f = try Self.fixture()
        for frame in f["allowedFrames"] as! [String] { #expect(BES.Guard.check(Self.bytes(frame)), "\(frame)") }
        for frame in f["blockedFrames"] as! [String] { #expect(!BES.Guard.check(Self.bytes(frame)), "\(frame)") }
        #expect(BES.Read.allCases.map(\.frame).allSatisfy(BES.Guard.check))
    }

    @Test func getterFramesMatchTheDocumentedBytes() throws {
        let allowed = Set((try Self.fixture()["allowedFrames"] as! [String]).map(Self.bytes))
        #expect(Set(BES.Read.allCases.map(\.frame)) == allowed)
        // Spot-check one by hand: battery query A5 00 06 0F 01 27 00 00 + CRC-8/MAXIM D0.
        #expect(BES.Read.battery.frame == [0xA5, 0x00, 0x06, 0x0F, 0x01, 0x27, 0x00, 0x00, 0xD0])
    }

    @Test func crc8MaximMatchesTheRealReply() {
        // Linde's real BES2600IHC battery reply (issue #13): last byte E7 is the CRC of the rest.
        let reply: [UInt8] = [0xA5, 0x00, 0x09, 0x21, 0x01, 0x00, 0x00, 0x03, 0x64, 0x64, 0x64, 0xE7]
        #expect(BES.crc8Maxim(Array(reply.dropLast())) == 0xE7)
        #expect(BES.replyCRCValid(reply))
        #expect(!BES.replyCRCValid(Array(reply.dropLast()) + [0x00]))   // wrong CRC
        // Every request the probe sends carries a valid CRC too.
        #expect(BES.Read.allCases.allSatisfy { BES.replyCRCValid($0.frame) })
    }

    @Test func framingLengthIsBodyPlusOne() {
        let body: [UInt8] = [0x12, 0x01, 0x39, 0x00, 0x01]
        let framed = BES.frame(body: body)
        #expect(framed.prefix(2) == ArraySlice([0xA5, 0x00]))
        #expect(framed[2] == UInt8(body.count + 1))
        #expect(Array(framed.dropFirst(3)) == body)
    }

    @Test func batteryParserMasksTopBit() throws {
        for b in try Self.fixture()["battery"] as! [[String: Any]] {
            let bat = try #require(BES.parseBattery(Self.bytes(b["stream"] as! String)))
            #expect(bat.left.percent == b["left"] as? Int)
            #expect(bat.right.percent == b["right"] as? Int)
            #expect(bat.case.percent == b["case"] as? Int)
        }
    }

    @Test func batteryParserReportsOutOfRangeAsUnknown() throws {
        let v = try #require(Self.fixture()["batteryUnknownCase"] as? [String: Any])
        let bat = try #require(BES.parseBattery(Self.bytes(v["stream"] as! String)))
        #expect(bat.case.percent == nil)   // 0x7F = 127 is out of range
        #expect(bat.left.percent == 75)
        #expect(bat.right.percent == 80)
    }

    @Test func batteryParserRejectsShortFrames() {
        #expect(BES.parseBattery([0xA5, 0x00, 0x06, 0x0F, 0x01, 0x27, 0x00, 0x00]) == nil)
    }

    @Test func eqParserReadsTheRealReplies() throws {
        let f = try #require(Self.fixture()["eq"] as? [String: Any])
        for key in ["normal", "custom"] {
            let reply = Self.bytes(f[key] as! String)
            let eq = try #require(BES.parseEQ(reply))
            #expect(eq.gainLeft == 2 && eq.gainRight == 2)
            let want = f["bands"] as! [[String: Double]]
            #expect(eq.bands.count == want.count)
            for (band, w) in zip(eq.bands, want) {
                #expect(band.type == 1 && band.frequency == Float(w["frequency"]!))
                #expect(band.gain == Float(w["gain"]!) && band.q == Float(w["q"]!))
            }
            // Broken replies are refused: cut off, a flipped bit, a band count that does not fit (checksum put right).
            #expect(BES.parseEQ(Array(reply.dropLast())) == nil)
            var flipped = reply; flipped[40] ^= 1
            #expect(BES.parseEQ(flipped) == nil)
            var count = Array(reply.dropLast()); count[17] = 11
            #expect(BES.parseEQ(count + [BES.crc8Maxim(count)]) == nil)
        }
        #expect(BES.parseEQ(Self.bytes("A500092101000003646464E7")) == nil)
        #expect(BES.parseEQ([]) == nil)
    }

    @Test func writeBackSendsOnlyWhatWasRead() throws {
        let f = try #require(Self.fixture()["eq"] as? [String: Any])
        let reply = Self.bytes(f["custom"] as! String)
        let frame = try #require(BES.writeBackFrame(of: reply))
        #expect(frame == Self.bytes(f["writeBack"] as! String))
        #expect(BES.replyCRCValid(Self.bytes(f["writeBackAnswer"] as! String)))   // the real answer to it
        #expect(BES.replyCRCValid(frame) && Int(frame[2]) == frame.count - 3)
        #expect(Array(frame[8..<(frame.count - 1)]) == Array(reply[9..<(reply.count - 1)]))
        #expect(BES.Guard.checkWriteBack(frame, of: reply))
        #expect(!BES.Guard.check(frame))   // the read allowlist stays read only
        // Every single changed byte is refused, even with a matching checksum.
        for i in 0..<(frame.count - 1) {
            var other = Array(frame.dropLast()); other[i] ^= 1
            #expect(!BES.Guard.checkWriteBack(other + [BES.crc8Maxim(other)], of: reply))
        }
        // No write from the normal EQ, a broken reply or another command's reply.
        #expect(BES.writeBackFrame(of: Self.bytes(f["normal"] as! String)) == nil)
        #expect(BES.writeBackFrame(of: Array(reply.dropLast())) == nil)
        #expect(BES.writeBackFrame(of: Self.bytes("A500092101000003646464E7")) == nil)
        #expect(!BES.Guard.checkWriteBack([], of: []))
    }

    @Test func bassTestLowersOnlyTwoBands() throws {
        let f = try #require(Self.fixture()["eq"] as? [String: Any])
        let reply = Self.bytes(f["custom"] as! String)
        let frame = try #require(BES.bassTestFrame(of: reply))
        #expect(frame == Self.bytes(f["bassTest"] as! String))
        #expect(BES.Guard.checkBassTest(frame, of: reply))
        #expect(!BES.Guard.checkWriteBack(frame, of: reply) && !BES.Guard.check(frame))
        for i in 0..<(frame.count - 1) {
            var other = Array(frame.dropLast()); other[i] ^= 1
            #expect(!BES.Guard.checkBassTest(other + [BES.crc8Maxim(other)], of: reply))
        }
        let lowered = try #require(BES.loweredReply(of: reply))
        #expect(lowered == Self.bytes(f["bassTestReply"] as! String))   // what the real earbuds reported
        let was = try #require(BES.parseEQ(reply)), now = try #require(BES.parseEQ(lowered))
        #expect(now.bands.map(\.gain) == [-11, -11] + was.bands.dropFirst(2).map(\.gain))
        #expect(BES.differsOnlyInTestBands(lowered, reply))
        #expect(BES.bassTestFrame(of: lowered) == nil)   // already low: never raises, never a second backup
        #expect(BES.bassTestFrame(of: Self.bytes(f["normal"] as! String)) == nil)
    }

    /// Simulated earbuds for the bass test.
    @MainActor final class Buds {
        var eq: [UInt8]
        var writes = 0
        var failWrites: Set<Int> = []        // these writes are lost
        var goneAfterWrite: Int?             // the connection drops after this write
        var clamp: Float?                    // the earbuds store this for the test bands instead
        var gone = false

        init(_ eq: [UInt8]) { self.eq = eq }

        var test: BESBassTest { BESBassTest(send: { await self.receive($0) }, pause: { _ in }) }

        func receive(_ frame: [UInt8]) async -> BESBassTest.Reply {
            if gone { return .init(bytes: nil, accepted: nil) }
            if frame == BES.Read.customEq.frame { return .init(bytes: eq, accepted: true) }
            #expect(frame[3] == 0x33)
            writes += 1
            if goneAfterWrite == writes { gone = true }
            if failWrites.contains(writes) { return .init(bytes: nil, accepted: false) }
            var next = Array(eq[..<9]) + frame[8..<(frame.count - 1)]
            if let clamp, writes == 1 {
                for at in [25, 41] { for i in 0..<4 { next[at + i] = UInt8(truncatingIfNeeded: clamp.bitPattern >> (8 * UInt32(i))) } }
            }
            eq = next + [BES.crc8Maxim(next)]
            return .init(bytes: [], accepted: true)
        }
    }

    @MainActor @Test func bassTestRunPutsTheBackupBack() async throws {
        let f = try #require(Self.fixture()["eq"] as? [String: Any])
        let original = Self.bytes(f["custom"] as! String)
        var saved: [UInt8]?
        func run(_ b: Buds) async -> BESBassTest.Report {
            await b.test.run(hold: .seconds(10), backUp: { saved = $0; #expect(b.writes == 0); return true }, lowered: {})
        }

        var buds = Buds(original)
        var report = await run(buds)
        #expect(report.tookValues && report.restored && buds.eq == original && buds.writes == 2 && saved == original)

        // No backup, no write.
        buds = Buds(original)
        report = await buds.test.run(hold: .zero, backUp: { _ in false }, lowered: {})
        #expect(report.sent == nil && buds.writes == 0)

        // Earbuds that limit the value: noticed, and still put back.
        buds = Buds(original); buds.clamp = -6
        report = await run(buds)
        #expect(!report.tookValues && report.restored && buds.eq == original)

        // The way back is lost: a new connection restores, and a second restore writes nothing more.
        buds = Buds(original); buds.failWrites = [2]
        report = await run(buds)
        #expect(!report.restored && buds.eq != original)
        #expect(await buds.test.restore(to: original) == .restored && buds.eq == original && buds.writes == 3)
        #expect(await buds.test.restore(to: original) == .restored && buds.writes == 3)

        // The connection drops while the bass is low, also with a limited value.
        buds = Buds(original); buds.goneAfterWrite = 1; buds.clamp = -6
        report = await run(buds)
        #expect(report.sent != nil && !report.restored)
        #expect(await buds.test.restore(to: original) == .unreadable)
        buds.gone = false
        #expect(await buds.test.restore(to: original) == .restored && buds.eq == original)

        // Another EQ on the earbuds is left alone.
        var other = Array(original.dropLast()); other[60] ^= 1
        buds = Buds(other + [BES.crc8Maxim(other)])
        #expect(await buds.test.restore(to: original) == .otherEQ && buds.writes == 0)
    }

    @Test func detectionSpotsTheBESService() {
        let services = [GATTService(uuid: UnknownDevice.normalizedUUID(BES.serviceUUID), primary: true, characteristics: [])]
        #expect(UnknownDevice.gattGuess(services: services) == "bes")
        #expect(BES.canProbe(uuids: [BES.serviceUUID]))
        #expect(!BES.canProbe(uuids: ["180A"]))
    }
}
