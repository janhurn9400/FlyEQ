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

    /// The key is still refused, straight and through the relay, also with the exact fix in it.
    @Test func writingIsStillRefused() {
        let key: [UInt8] = [0x06, 0xE1]
        let write = RaceFrame.encode(type: .command, id: RaceID.nvkeyWrite, payload: key + Self.value)
        #expect(!OutgoingGuard.check(write).allowed)
        let relayed = RaceFrame.encode(type: .command, id: RaceID.relay, payload: [5, 7] + write)
        #expect(!OutgoingGuard.check(relayed).allowed)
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
