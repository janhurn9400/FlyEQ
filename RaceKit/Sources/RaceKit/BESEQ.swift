import Foundation

/// A freely adjustable EQ on BES2600 earbuds, approved 2026-12-27 for test builds and 2026-12-28 for the normal app on
/// iPhone and Mac. The custom EQ is read and backed up, every change is built on that backup, passes `BES.Guard.checkEQ`, and is read back and compared. Values the
/// earbuds take differently are undone at once. Knows nothing of Bluetooth, so the tests can run it against simulated
/// earbuds.
@MainActor
public final class BESEQ {
    public struct Reply: Sendable {
        public let bytes: [UInt8]?
        /// The Bluetooth acknowledgement (nil = no word).
        public let accepted: Bool?
        public init(bytes: [UInt8]?, accepted: Bool?) { self.bytes = bytes; self.accepted = accepted }
    }

    /// Kept on the device until the earbuds report the original again.
    public struct Backup: Codable, Equatable, Sendable {
        public let original: [UInt8]
        /// What the earbuds may hold because of us: the EQ before the last write, the one written, and any odd value
        /// they reported after it. Anything else came from somewhere else and is not overwritten unasked.
        public internal(set) var ours: [[UInt8]] = []
        /// EQs from somewhere else that the user replaced, newest last. Only kept so nothing is lost.
        public internal(set) var replaced: [[UInt8]]?
    }

    public enum Opened: Sendable, Equatable {
        case original       // the earbuds hold the backed up EQ
        case changed        // they still hold an EQ from this test
        case otherEQ        // they hold neither; nothing was written
        case unreadable, unsupported, notSaved
    }

    public enum Applied: Sendable, Equatable {
        /// Taken over exactly. `share` below 1: the change was scaled down to stay as loud as before.
        case applied(share: Double)
        case notTaken                       // the earbuds kept the EQ they had
        case differs(restored: Bool)        // they reported other values, the original was written back
        case lost                           // no answer after the write
        case refused                        // not possible within the limits, nothing was written
    }

    public enum Restored: Sendable, Equatable { case restored, otherEQ, unreadable, failed }

    /// One write for the report.
    public struct Step: Sendable {
        public let sent: [UInt8]
        public let accepted: Bool?
        public let answer: [UInt8]?
        public let readBack: [UInt8]?
        public let duration: Duration
    }

    public private(set) var backup: Backup?
    /// The EQ the earbuds reported last.
    public private(set) var current: [UInt8]?
    public private(set) var steps: [Step] = []
    private var writing = false
    private let store: @MainActor (Backup?) -> Bool
    private let send: @MainActor ([UInt8]) async -> Reply

    init(stored: Backup?, store: @escaping @MainActor (Backup?) -> Bool, send: @escaping @MainActor ([UInt8]) async -> Reply) {
        backup = stored
        self.store = store
        self.send = send
    }

    /// Reads the EQ twice and saves it, or picks up an earlier test with its backup.
    public func open() async -> Opened {
        guard let now = await readEQ(), await readEQ() == now else { return .unreadable }
        current = now
        if let backup {
            if now == backup.original { return .original }
            return backup.ours.contains(now) ? .changed : .otherEQ
        }
        guard BES.tunable(now) != nil else { return .unsupported }
        guard save(Backup(original: now)) else { return .notSaved }
        return .original
    }

    /// What the earbuds hold, as last read.
    public var holds: Opened {
        guard let backup, let current else { return .unreadable }
        return current == backup.original ? .original : backup.ours.contains(current) ? .changed : .otherEQ
    }

    /// Reads the EQ again (another device or app may have changed it).
    public func recheck() async {
        guard !writing, let now = await readEQ(), !writing else { return }
        current = now
    }

    /// The EQ the earbuds hold becomes the one FlyEQ builds on and goes back to (the user's choice).
    public func adoptCurrent() -> Bool {
        guard let backup, let current, BES.tunable(current) != nil else { return false }
        return save(Backup(original: current, replaced: Self.adding(backup.original, to: backup.replaced)))
    }

    private static func adding(_ eq: [UInt8], to list: [[UInt8]]?) -> [[UInt8]] {
        Array(((list ?? []).filter { $0 != eq } + [eq]).suffix(5))
    }

    /// Sends the original EQ with `changes` on top. An EQ from somewhere else stays, unless `force` (the user's choice).
    public func apply(_ changes: [PEQBand], force: Bool = false) async -> Applied {
        guard let original = backup?.original, let before = current else { return .refused }
        let known = before == original || backup?.ours.contains(before) == true
        guard known || force else { return .refused }
        guard let tuned = await Task.detached(operation: { BES.tuned(original, changes: changes) }).value else { return .refused }
        if tuned.reply == before { return .applied(share: tuned.share) }
        guard let frame = BES.setFrame(for: tuned.reply),
              tuned.reply == original ? BES.Guard.checkWriteBack(frame, of: original) : BES.Guard.checkEQ(frame, of: original),
              save(Backup(original: original, ours: [before, tuned.reply].filter { $0 != original },
                          replaced: known ? backup?.replaced : Self.adding(before, to: backup?.replaced))) else { return .refused }
        for _ in 0..<2 {
            guard let now = await write(frame) else { return .lost }
            if now == tuned.reply { return .applied(share: tuned.share) }
            if now != before {
                backup?.ours.append(now)
                _ = store(backup)
                return .differs(restored: await restore() == .restored)
            }
        }
        return .notTaken
    }

    /// Sends the EQ the earbuds already report once more: after a restart they may hold it without playing it.
    public func sendAgain() async -> Applied {
        guard let backup, let held = current, held != backup.original, backup.ours.contains(held),
              let frame = BES.setFrame(for: held), BES.Guard.checkEQ(frame, of: backup.original) else { return .refused }
        guard let now = await write(frame) else { return .lost }
        if now == held { return .applied(share: 1) }
        self.backup?.ours.append(now)
        _ = store(self.backup)
        return .differs(restored: await restore() == .restored)
    }

    /// Writes the original back. An EQ that is not from this test stays, unless `force` (the user's choice).
    public func restore(force: Bool = false) async -> Restored {
        guard let backup, let frame = BES.writeBackFrame(of: backup.original),
              BES.Guard.checkWriteBack(frame, of: backup.original) else { return .failed }
        guard var now = await readEQ() else { return .unreadable }
        current = now
        let known = now == backup.original || backup.ours.contains(now)
        guard known || force else { return .otherEQ }
        if !known {
            guard save(Backup(original: backup.original, ours: backup.ours, replaced: Self.adding(now, to: backup.replaced)))
            else { return .failed }
        }
        for _ in 0..<2 where now != backup.original {
            guard let read = await write(frame) else { return .failed }
            now = read
        }
        guard now == backup.original else { return .failed }
        _ = save(Backup(original: backup.original, replaced: self.backup?.replaced))
        return .restored
    }

    /// Call when done: with the original back on the earbuds, the backup is no longer needed.
    public func close() {
        guard let backup, current == backup.original, store(nil) else { return }
        self.backup = nil
    }

    private func save(_ new: Backup) -> Bool {
        guard store(new) else { return false }
        backup = new
        return true
    }

    private func write(_ frame: [UInt8]) async -> [UInt8]? {
        writing = true
        defer { writing = false }
        let clock = ContinuousClock(), start = clock.now
        let reply = await send(frame)
        let now = await readEQ()
        if let now { current = now }
        if steps.count >= 20 { steps.removeFirst() }
        steps.append(Step(sent: frame, accepted: reply.accepted, answer: reply.bytes, readBack: now, duration: clock.now - start))
        return now
    }

    /// The EQ reply, asked for a second time when the first answer is no valid EQ.
    private func readEQ() async -> [UInt8]? {
        let frame = BES.Read.customEq.frame
        guard BES.Guard.check(frame) else { return nil }
        for _ in 0..<2 {
            if let bytes = await send(frame).bytes, BES.parseEQ(bytes) != nil, bytes[3] == 0x32 { return bytes }
        }
        return nil
    }
}
