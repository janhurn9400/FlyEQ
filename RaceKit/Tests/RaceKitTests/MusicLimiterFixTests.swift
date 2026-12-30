import Foundation
import Testing
@testable import RaceKit

struct MusicLimiterFixTests {
    /// Made-up data with real limits: the headphones' own file stays out of the repo.
    static let value: [UInt8] = {
        var v = (0..<960).map { UInt8(truncatingIfNeeded: $0 &* 7) }
        v[0] = 1
        v.replaceSubrange(MusicLimiterFix.range, with: MusicLimiterFix.originals[0].limits)
        return v
    }()
    static let known = [MusicLimiterFix.Original(sha256: MusicLimiterFix.checksum(value), limits: MusicLimiterFix.originals[0].limits)]

    @Test func changesOnlyTheLimitsAndGoesBackExactly() throws {
        let fixed = try #require(MusicLimiterFix.applied(to: Self.value, originals: Self.known))
        let changed = Self.value.indices.filter { Self.value[$0] != fixed[$0] }
        #expect(changed.allSatisfy(MusicLimiterFix.range.contains))
        #expect(fixed.count == 960 && fixed[0] == 1)
        #expect(MusicLimiter(nvkeyValue: Self.value)?.limitDB == -5)
        #expect(MusicLimiter(nvkeyValue: fixed)?.limitDB == 0)
        #expect(MusicLimiterFix.cup(Self.value, originals: Self.known) == .original)
        #expect(MusicLimiterFix.cup(fixed, originals: Self.known) == .fixed)
        #expect(MusicLimiterFix.restored(fixed, originals: Self.known) == Self.value)
        #expect(MusicLimiterFix.fields.flatMap { Array($0.bytes) } == Array(MusicLimiterFix.range))
        let before = MusicLimiterFix.fields.map { $0.levelDB(in: Self.value) ?? 0 }
        #expect(zip(before, [-5, -21.9, -28, -5]).allSatisfy { abs($0 - $1) < 0.1 })
        #expect(MusicLimiterFix.fields.allSatisfy { $0.levelDB(in: fixed) == 0 })
        // Never twice, and never a backup of the fix as if it were the original.
        #expect(MusicLimiterFix.applied(to: fixed, originals: Self.known) == nil)
        #expect(MusicLimiterFix.restored(Self.value, originals: Self.known) == nil)
    }

    @Test func anythingElseIsUnknown() throws {
        let fixed = try #require(MusicLimiterFix.applied(to: Self.value, originals: Self.known))
        for source in [Self.value, fixed] {
            for at in [0, 0x43, 0x44, 0x53, 0x54, 959] {
                var damaged = source
                damaged[at] ^= 1
                #expect(MusicLimiterFix.cup(damaged, originals: Self.known) == .unknown)
                #expect(MusicLimiterFix.applied(to: damaged, originals: Self.known) == nil)
                #expect(MusicLimiterFix.restored(damaged, originals: Self.known) == nil)
            }
        }
        #expect(MusicLimiterFix.cup(Array(Self.value.dropLast()), originals: Self.known) == .unknown)
        #expect(MusicLimiterFix.cup([], originals: Self.known) == .unknown)
        #expect(MusicLimiterFix.cup(Self.value) == .unknown)
    }

    @Test func bothCupsCount() {
        #expect(MusicLimiterFix.state(.original, .original) == .original)
        #expect(MusicLimiterFix.state(.fixed, .fixed) == .fixed)
        #expect(MusicLimiterFix.state(.original, .fixed) == .mixed)
        #expect(MusicLimiterFix.state(.fixed, .unknown) == .unknown)
        #expect(MusicLimiterFix.state(.fixed, nil) == .oneCupMissing)
    }

    /// Only the two known values pass, straight and through the relay; the key is never open for anything else.
    @Test func onlyTheKnownValuesMayBeWritten() throws {
        let key: [UInt8] = [0x06, 0xE1]
        func allowed(_ value: [UInt8], key: [UInt8] = key) -> [Bool] {
            let write = RaceFrame.encode(type: .command, id: RaceID.nvkeyWrite, payload: key + value)
            let relayed = RaceFrame.encode(type: .command, id: RaceID.relay, payload: [5, 7] + write)
            return [OutgoingGuard.check(write).allowed, OutgoingGuard.check(relayed).allowed]
        }
        // Without the test data known: refused.
        #expect(allowed(Self.value) == [false, false])
        try MusicLimiterFix.$originals.withValue(Self.known) {
            let fixed = try #require(MusicLimiterFix.applied(to: Self.value))
            #expect(allowed(Self.value) == [true, true])
            #expect(allowed(fixed) == [true, true])
            for value in [Self.value, fixed] {
                #expect(allowed(value, key: [0x07, 0xE1]) == [false, false])
                #expect(allowed(Array(value.dropLast())) == [false, false])
                var off = value
                off[0] = 0
                #expect(allowed(off) == [false, false])
            }
        }
    }

    /// Against the maintainer's real files, local only: `E106_DIR=<folder> swift test`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["E106_DIR"] != nil))
    func realFiles() throws {
        let dir = URL(filePath: try #require(ProcessInfo.processInfo.environment["E106_DIR"]))
        func file(_ name: String) throws -> [UInt8] {
            let hex = Array(try String(contentsOf: dir.appending(path: name), encoding: .utf8).filter(\.isHexDigit))
            return stride(from: 0, to: hex.count, by: 2).map { UInt8(String(hex[$0...$0 + 1]), radix: 16)! }
        }
        let original = try file("E106_BACKUP_original.txt"), fixed = try file("E106_WRITE_mid0.txt")
        #expect(MusicLimiterFix.applied(to: original) == fixed)
        #expect(MusicLimiterFix.restored(fixed) == original)
        #expect(MusicLimiterFix.state(agent: fixed, partner: original) == .mixed)
        for other in ["flat", "flat_old", "flat_v2", "mid", "v2full", "v2off", "byte0_00"] {
            #expect(MusicLimiterFix.cup(try file("E106_WRITE_\(other).txt")) == .unknown)
        }
    }
}

/// Writing the bass fix to simulated headphones, with everything that can go wrong on the way.
@MainActor
struct MusicLimiterWriteTests {
    private static let key = MusicLimiter.nvkey
    private static let original = MusicLimiterFixTests.value
    private static let fixed: [UInt8] = {
        var v = original
        v.replaceSubrange(MusicLimiterFix.range, with: (0..<4).flatMap { _ in [0, 0, 0, 8] as [UInt8] })
        return v
    }()

    private func run(agent: [UInt8] = original, partner: [UInt8]? = original, chip: String = "AB1562E",
                     _ body: @MainActor (BudsSession, MockBuds) async throws -> Void) async throws {
        try await MusicLimiterFix.$originals.withValue(MusicLimiterFixTests.known) {
            let buds = MockBuds()
            buds.chipName = chip
            buds.settings = Array(buds.settings.prefix(12))
            buds.settings[10] = 0x30
            buds.targets = partner == nil ? [0, 0] : [0, 0, 2, 8, 5, 7, 3, 5]
            buds.nvkeys[Self.key] = agent
            buds.partnerNVKeys[Self.key] = partner
            let s = BudsSession(transport: buds)
            s.liveEQUnlocked = { true }
            try await s.refresh()
            try await body(s, buds)
        }
    }

    private func writes(_ buds: MockBuds) -> Int {
        buds.written.filter { frame in
            guard let p = try? RaceFrame.decode(frame) else { return false }
            return p.id == RaceID.nvkeyWrite
                || p.id == RaceID.relay && (try? RaceFrame.decode(Array(p.payload[2...])))?.id == RaceID.nvkeyWrite
        }.count
    }

    @Test func thereAndBack() async throws {
        try await run { s, buds in
            var saved: MusicLimiterReading?
            var steps: [MusicLimiterStep] = []
            let after = try await s.setMusicLimiter(fixed: true) { saved = $0; #expect(writes(buds) == 0) } progress: { steps.append($0) }
            #expect(after.state == .fixed && saved?.state == .original)
            #expect(buds.nvkeys[Self.key] == Self.fixed && buds.partnerNVKeys[Self.key] == Self.fixed)
            #expect(steps == [.reading, .backedUp, .writing(.other), .readBack(.other), .writing(.connected),
                              .readBack(.connected), .finished])
            // Again: nothing to do, nothing written.
            let n = writes(buds)
            try await s.setMusicLimiter(fixed: true) { _ in }
            #expect(writes(buds) == n)
            let done1 = try await s.setMusicLimiter(fixed: false) { _ in }
            #expect(done1.state == .original)
            #expect(buds.nvkeys[Self.key] == Self.original && buds.partnerNVKeys[Self.key] == Self.original)
        }
    }

    @Test func asksAgainForMissingAnswers() async throws {
        func read(_ s: BudsSession, _ retries: inout Int) async throws -> MusicLimiterReading {
            var n = 0
            defer { retries = n }
            return try await s.readMusicLimiterBothCups(attempts: 3, pause: .milliseconds(10),
                                                        timeouts: (.milliseconds(200), .milliseconds(200))) { _ in n += 1 }
        }
        func reads(_ buds: MockBuds) -> Int {
            buds.written.filter { $0 == FlyccCommand.requestNVKey(MusicLimiter.nvkey) }.count
        }
        for (connected, other, cut) in [(0, 0, 0), (1, 0, 0), (0, 2, 0), (0, 0, 2), (1, 1, 0)] {
            try await run { s, buds in
                buds.losesLimiter = (connected, other)
                buds.cutsLimiter = cut
                var retries = 0
                let now = try await read(s, &retries)
                #expect(now.state == .original)
                #expect(retries == connected + other + cut)
                #expect(reads(buds) == connected + 1)  // what was read stays
                #expect(writes(buds) == 0)
            }
        }
        // Three times nothing: that is the end of it.
        try await run { s, buds in
            buds.losesLimiter = (0, 9)
            var retries = 0
            await #expect(throws: BudsError.timeout) { _ = try await read(s, &retries) }
            #expect(retries == 2 && buds.losesLimiter.other == 6)
        }
    }

    /// The limit Clean Bass works with: a lost answer must not leave the app with an old value.
    @Test func limitIsAskedForAgain() async throws {
        try await run { s, buds in
            buds.losesLimiter = (2, 0)
            let limit = try await s.readMusicLimiter(timeout: .milliseconds(200))?.limitDB
            #expect(limit == -5)
            buds.losesLimiter = (3, 0)
            await #expect(throws: BudsError.timeout) { _ = try await s.readMusicLimiter(timeout: .milliseconds(200)) }
        }
    }

    @Test func repairsOneCup() async throws {
        for fixed in [true, false] {
            try await run(agent: Self.original, partner: Self.fixed) { s, buds in
                let mixed = try await s.readMusicLimiterBothCups()
                #expect(mixed.state == .mixed)
                let after = try await s.setMusicLimiter(fixed: fixed) { _ in }
                #expect(after.state == (fixed ? .fixed : .original))
                #expect(writes(buds) == 1)
            }
        }
    }

    @Test func writesNothingWhenUnsure() async throws {
        struct NoSpace: Error {}
        var unknown = Self.original
        unknown[300] ^= 1
        try await run(partner: unknown) { s, buds in
            await #expect(throws: MusicLimiterError.unknownData) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(writes(buds) == 0)
        }
        try await run(partner: nil) { s, buds in
            await #expect(throws: MusicLimiterError.cupMissing) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(writes(buds) == 0)
        }
        try await run { s, buds in
            await #expect(throws: NoSpace.self) { try await s.setMusicLimiter(fixed: true) { _ in throw NoSpace() } }
            #expect(writes(buds) == 0)
        }
        // Another chip, even with the same data (the Max V3P with AB1562F or AB1561M really has it).
        for chip in ["AB1571AM_Earbuds", "AB1562F_Headphone", "AB1561M_Headphone"] {
            try await run(chip: chip) { s, buds in
                await #expect(throws: (any Error).self) { try await s.setMusicLimiter(fixed: true) { _ in } }
                #expect(writes(buds) == 0)
            }
        }
    }

    @Test func undoesAfterAFailure() async throws {
        // The second cup took the fix, the connected one refuses it.
        try await run { s, buds in
            buds.failWritesTo = Self.key
            await #expect(throws: MusicLimiterError.undone) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(buds.nvkeys[Self.key] == Self.original && buds.partnerNVKeys[Self.key] == Self.original)
        }
        try await run { s, buds in
            buds.failPartnerWritesTo = Self.key
            await #expect(throws: MusicLimiterError.undone) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(buds.nvkeys[Self.key] == Self.original && buds.partnerNVKeys[Self.key] == Self.original)
        }
        // Answered OK, stored something else.
        try await run { s, buds in
            buds.garbleWritesTo = Self.key
            await #expect(throws: MusicLimiterError.undone) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(buds.nvkeys[Self.key] == Self.original && buds.partnerNVKeys[Self.key] == Self.original)
        }
    }

    @Test func brokenLinkCanBeRepaired() async throws {
        try await run { s, buds in
            buds.dropAfterWriteTo = Self.key
            await #expect(throws: MusicLimiterError.unfinished) { try await s.setMusicLimiter(fixed: true) { _ in } }
            #expect(buds.nvkeys[Self.key] == Self.original && buds.partnerNVKeys[Self.key] == Self.fixed)
            buds.dropAfterWriteTo = nil
            buds.isReady = true
            buds.onReady?()
            try await s.refresh()
            let done2 = try await s.setMusicLimiter(fixed: false) { _ in }
            #expect(done2.state == .original)
        }
        // Even data that was cut up can be replaced, but only with the known factory value handed in.
        var torn = Self.fixed
        torn.replaceSubrange(500..<960, with: [UInt8](repeating: 0xFF, count: 460))
        try await run(partner: torn) { s, buds in
            await #expect(throws: MusicLimiterError.unknownData) { try await s.setMusicLimiter(fixed: false, recovery: torn) { _ in } }
            #expect(writes(buds) == 0)
            let done3 = try await s.setMusicLimiter(fixed: false, recovery: Self.original) { _ in }
            #expect(done3.state == .original)
        }
    }

    @Test func onlyTheSameHeadphonesAreRepaired() {
        MusicLimiterFix.$originals.withValue(MusicLimiterFixTests.known) {
            let original = Self.original
            var torn = Self.fixed
            torn[700] ^= 0xFF
            func recovery(_ agent: [UInt8], _ partner: [UInt8]?, on: String?, backup: [UInt8]? = nil) -> [UInt8]? {
                let backup = backup ?? original
                return MusicLimiterFix.recovery(backup: MusicLimiterReading(agent: backup, partner: backup), brokeOffOn: "ble:1",
                                         now: MusicLimiterReading(agent: agent, partner: partner), device: on)
            }
            #expect(recovery(torn, torn, on: "ble:1") == Self.original)
            #expect(recovery(torn, torn, on: "ble:2") == nil)
            #expect(recovery(torn, torn, on: nil) == nil)
            // Paired again: the cup that was not being written proves it.
            #expect(recovery(torn, Self.original, on: "ble:2") == Self.original)
            #expect(recovery(Self.fixed, torn, on: "ble:2") == Self.original)
            #expect(recovery(torn, nil, on: "ble:1") == nil)
            #expect(recovery(torn, torn, on: "ble:1", backup: torn) == nil)
        }
    }

    @Test func theWriteItselfChecksTheModel() {
        func fits(_ chip: String?, _ firmware: String?) -> Bool {
            MusicLimiterFix.fits(chipName: chip, firmware: firmware, info: nil)
        }
        #expect(fits("AB1562E", "V310.6.25.13"))
        #expect(fits("AB1562AE_Headphone", "V310.6.25.13"))
        #expect(fits("AB1562E", nil))
        #expect(!fits("AB1562E", "V310.6.505.1"))  // Pro 2 V5.2 TB on the same chip
        #expect(!fits("AB1562F", "V152.6.230.5"))  // Max V3P
        #expect(!fits("AB1561M", "V152.6.230.5"))
        #expect(!fits(nil, nil))
    }

    @Test func thePickedModelDoesNotOutvoteTheHeadphones() {
        #expect(MusicLimiterFix.isOffered(model: "tb-max-v3", detected: "tb-max-v3"))
        #expect(MusicLimiterFix.isOffered(model: "tb-max-v3", detected: nil))
        #expect(!MusicLimiterFix.isOffered(model: "tb-max-v3", detected: "tb-pro2-v5.2"))
        #expect(!MusicLimiterFix.isOffered(model: "tb-pro2-v5.2", detected: "tb-max-v3"))
        #expect(!MusicLimiterFix.isOffered(model: nil, detected: nil))
    }
}
