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

    static func customEQ() throws -> [UInt8] {
        bytes(try #require(Self.fixture()["eq"] as? [String: Any])["custom"] as! String)
    }

    static func changes(_ gains: [Double]) -> [PEQBand] {
        zip([32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], gains).map { PEQBand(frequency: $0, gain: $1, q: 1.4) }
    }

    /// A reply with single float32 values replaced (payload offset: 0/4 total gain, 12 + 16n: type, gain, frequency, Q).
    static func patched(_ reply: [UInt8], _ values: [Int: Float]) -> [UInt8] {
        var r = Array(reply.dropLast())
        for (at, v) in values { for i in 0..<4 { r[9 + at + i] = UInt8(truncatingIfNeeded: v.bitPattern >> (8 * UInt32(i))) } }
        return r + [BES.crc8Maxim(r)]
    }

    @Test func eqGuardHoldsEveryLimit() throws {
        let original = try Self.customEQ()
        func allowed(_ values: [Int: Float]) -> Bool {
            BES.setFrame(for: Self.patched(original, values)).map { BES.Guard.checkEQ($0, of: original) } ?? false
        }
        #expect(allowed([:]) && allowed([16: -11, 32: -11]))   // unchanged, and the finished bass test
        #expect(allowed([16: -12]) && !allowed([16: -12.1]))
        // Loud bands need a lower total gain; more than 12 dB is refused even then.
        #expect(!allowed([16: 6]) && allowed([0: -5, 4: -5, 16: 6]))
        #expect(!allowed([0: -5, 4: -5, 48: 12.1]))
        #expect(!allowed([0: 2.1, 4: 2.1, 16: -12]) && !allowed([0: -5.1, 4: -5.1]) && !allowed([0: 1]))   // total gain, one side only
        #expect(!allowed([20: 19]) && !allowed([20: 20001]) && allowed([20: 20]))
        #expect(!allowed([24: 0.29]) && !allowed([24: 5.1]) && allowed([24: 0.3]))
        #expect(!allowed([16: .nan]) && !allowed([20: .infinity]))
        #expect(!allowed([12: Float(bitPattern: 0)]) && !allowed([12: Float(bitPattern: 2)]))   // other filter types
        #expect(!allowed([8: Float(bitPattern: 9)]))                                             // band count

        // Header, length and checksum are fixed.
        let frame = try #require(BES.setFrame(for: original))
        for i in 0..<8 {
            var other = Array(frame.dropLast()); other[i] ^= 1
            #expect(!BES.Guard.checkEQ(other + [BES.crc8Maxim(other)], of: original))
        }
        #expect(!BES.Guard.checkEQ(Array(frame.dropLast()) + [frame.last! ^ 1], of: original))
        #expect(!BES.Guard.checkEQ([], of: original) && !BES.Guard.checkEQ(frame, of: []) && !BES.Guard.check(frame))
        #expect(BES.tunable(Self.patched(original, [16: 13])) == nil)
        #expect(BES.tunable(Self.bytes(try #require(Self.fixture()["eq"] as? [String: Any])["normal"] as! String)) == nil)
    }

    @Test func tunedEQFollowsTheSlidersAndStaysInside() throws {
        let original = try Self.customEQ(), was = try #require(BES.tunable(original))
        #expect(BES.tuned(original, changes: [])?.reply == original)
        #expect(BES.tuned(original, changes: Self.changes(Array(repeating: 0, count: 10)))?.reply == original)
        let sets: [[Double]] = [
            [-6, -6, 0, 0, 0, 0, 0, 0, 0, 0], [3, 3, 0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 3, 3, 0],
            [4, 2, 0, -2, -3, -2, 0, 2, 4, 5], [6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        ]
        for gains in sets {
            let t = try #require(BES.tuned(original, changes: Self.changes(gains))), eq = try #require(BES.parseEQ(t.reply))
            #expect(BES.Guard.checkEQ(try #require(BES.setFrame(for: t.reply)), of: original) && t.share == 1, "\(gains)")
            // Same shape as asked for, whatever the overall level.
            let want = zip(was.responseDB, AirohaPEQ.responseDB(Self.changes(gains), at: PEQFit.grid)).map(+)
            let diff = zip(PEQFit.grid, zip(eq.responseDB, want)).filter { (30...16000).contains($0.0) }.map { $0.1.0 - $0.1.1 }
            #expect(diff.max()! - diff.min()! < 2.5, "\(gains): \(diff.max()! - diff.min()!)")
        }
        // Everything up, down and alternating: always sendable, never louder than before, and honest about the cut.
        for gains in [Array(repeating: 12.0, count: 10), Array(repeating: -12, count: 10), (0..<10).map { $0 % 2 == 0 ? 12 : -12 },
                      (0..<10).map { $0 % 2 == 0 ? -12 : 12 }] {
            let t = try #require(BES.tuned(original, changes: Self.changes(gains)))
            #expect(BES.Guard.checkEQ(try #require(BES.setFrame(for: t.reply)), of: original))
            if gains[0] == 12 { #expect(t.share < 1) }
        }
    }

    /// Simulated earbuds for the EQ test.
    @MainActor final class Buds {
        var eq: [UInt8]
        var writes = 0
        var lost: Set<Int> = []              // these writes do nothing
        var goneAfterWrite: Int?             // the connection drops after this write
        var clampWrite: Int?                 // after this write they hold another gain than sent
        var gone = false
        var stored: BESEQTest.Backup?
        var canStore = true

        let normal: [UInt8]

        init(_ eq: [UInt8]) {
            self.eq = eq
            normal = BESReadsTests.bytes((try! BESReadsTests.fixture()["eq"] as! [String: Any])["normal"] as! String)
        }

        /// A new connection.
        func connect() -> BESEQTest {
            gone = false
            return BESEQTest(stored: stored, store: { if self.canStore { self.stored = $0 }; return self.canStore },
                             send: { await self.receive($0) })
        }

        func receive(_ frame: [UInt8]) async -> BESEQTest.Reply {
            if gone { return .init(bytes: nil, accepted: nil) }
            if frame == BES.Read.customEq.frame { return .init(bytes: eq, accepted: true) }
            if frame == BES.Read.normalEq.frame { return .init(bytes: normal, accepted: true) }
            #expect(frame[3] == 0x33 && stored != nil)   // never a write without a backup
            writes += 1
            if goneAfterWrite == writes { gone = true }
            if lost.contains(writes) { return .init(bytes: nil, accepted: false) }
            let next = Array(eq[..<9]) + frame[8..<(frame.count - 1)]
            eq = next + [BES.crc8Maxim(next)]
            if clampWrite == writes { eq = BESReadsTests.patched(eq, [16: -1.5]) }
            return .init(bytes: BESReadsTests.bytes("A500073302150000 00FB".replacingOccurrences(of: " ", with: "")), accepted: true)
        }
    }

    @MainActor @Test func eqTestAppliesAndRestores() async throws {
        let original = try Self.customEQ(), bass = Self.changes([-6, -6]), treble = Self.changes([0, 0, 0, 0, 0, 0, 0, 0, 4, 4])
        let buds = Buds(original)
        var test = buds.connect()
        #expect(await test.open() == .original && buds.writes == 0 && buds.stored?.original == original)
        #expect(await test.apply(bass) == .applied(share: 1) && buds.eq != original)
        #expect(await test.apply(bass) == .applied(share: 1) && buds.writes == 1)   // nothing new, nothing sent
        let first = buds.eq
        #expect(await test.normalEQ() == buds.normal && test.current == first)   // reads the other EQ, forgets nothing
        #expect(await test.apply(treble) == .applied(share: 1) && buds.eq != first)
        test.close()
        #expect(buds.stored?.original == original)   // still changed: the backup stays

        // A new connection finds the changed EQ (it survived a restart) or the original.
        test = buds.connect()
        #expect(await test.open() == .changed)
        #expect(await test.restore() == .restored && buds.eq == original)
        test.close()
        #expect(buds.stored == nil)
        // All sliders back at zero is the original, byte for byte.
        test = buds.connect()
        _ = await test.open()
        _ = await test.apply(bass)
        #expect(await test.apply([]) == .applied(share: 1) && buds.eq == original)
    }

    @MainActor @Test func eqTestSurvivesTrouble() async throws {
        let original = try Self.customEQ(), bass = Self.changes([-6, -6])
        // One lost write is repeated, two are reported.
        var buds = Buds(original); buds.lost = [1]
        var test = buds.connect()
        _ = await test.open()
        #expect(await test.apply(bass) == .applied(share: 1) && buds.writes == 2)
        buds = Buds(original); buds.lost = [1, 2]
        test = buds.connect()
        _ = await test.open()
        #expect(await test.apply(bass) == .notTaken && buds.eq == original)

        // Other values than sent: undone at once.
        buds = Buds(original); buds.clampWrite = 1
        test = buds.connect()
        _ = await test.open()
        #expect(await test.apply(bass) == .differs(restored: true) && buds.eq == original)

        // The connection drops during a write, before or after the earbuds took it.
        for taken in [true, false] {
            buds = Buds(original); buds.goneAfterWrite = 2
            if !taken { buds.lost = [2] }
            test = buds.connect()
            _ = await test.open()
            _ = await test.apply(bass)
            #expect(await test.apply(Self.changes([3, 3])) == .lost)
            test.close()
            test = buds.connect()
            #expect(await test.open() == .changed && buds.stored != nil)
            #expect(await test.restore() == .restored && buds.eq == original)
        }

        // An EQ from somewhere else is left alone, unless the user asks for the saved one.
        buds = Buds(original)
        test = buds.connect()
        _ = await test.open()
        _ = await test.apply(bass)
        let foreign = Self.patched(original, [16: -4])
        buds.eq = foreign
        test = buds.connect()
        #expect(await test.open() == .otherEQ)
        #expect(await test.apply(bass) == .refused)
        #expect(await test.restore() == .otherEQ && buds.eq == foreign)
        #expect(await test.restore(force: true) == .restored && buds.eq == original)

        // No backup, no write. No EQ FlyEQ can build on, no test.
        buds = Buds(original); buds.canStore = false
        test = buds.connect()
        #expect(await test.open() == .notSaved)
        #expect(await test.apply(bass) == .refused && buds.writes == 0)
        buds = Buds(Self.patched(original, [12: Float(bitPattern: 2)]))
        #expect(await buds.connect().open() == .unsupported && buds.stored == nil)
    }

    @Test func detectionSpotsTheBESService() {
        let services = [GATTService(uuid: UnknownDevice.normalizedUUID(BES.serviceUUID), primary: true, characteristics: [])]
        #expect(UnknownDevice.gattGuess(services: services) == "bes")
        #expect(BES.canProbe(uuids: [BES.serviceUUID]))
        #expect(!BES.canProbe(uuids: ["180A"]))
    }
}
