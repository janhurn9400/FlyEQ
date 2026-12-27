import Foundation

/// The first audible EQ change on BES2600 earbuds, approved 2026-12-27 for this test alone: the custom EQ is read and
/// backed up, its 60 and 100 Hz bands go down to -11 dB for a few seconds, then the backup is written back and checked.
/// Knows nothing of Bluetooth, so the tests can run it against simulated earbuds. Every frame passes `BES.Guard`.
@MainActor
public struct BESBassTest {
    public struct Reply: Sendable {
        public let bytes: [UInt8]?
        /// The Bluetooth acknowledgement (nil = no word).
        public let accepted: Bool?
        public init(bytes: [UInt8]?, accepted: Bool?) { self.bytes = bytes; self.accepted = accepted }
    }

    /// Raw replies of one run. `sent` is nil when nothing was written.
    public struct Report: Sendable {
        public internal(set) var deviceName: String?
        public internal(set) var before: [UInt8]?
        public internal(set) var sent: [UInt8]?
        public internal(set) var accepted: Bool?
        public internal(set) var answer: [UInt8]?
        public internal(set) var during: [UInt8]?
        public internal(set) var restoreAnswer: [UInt8]?
        public internal(set) var after: [UInt8]?
        /// The earbuds reported exactly the lowered EQ while it was on.
        public var tookValues: Bool { during != nil && during == before.flatMap(BES.loweredReply) }
        /// The earbuds report the backup again.
        public var restored: Bool { before != nil && after == before }
    }

    public enum Restore: Sendable, Equatable {
        case restored       // the earbuds report the backup (written now, or already in place)
        case unreadable     // the EQ could not be read, nothing was written
        case otherEQ        // the earbuds hold an EQ that is not from this test, nothing was written
        case failed         // written, but the backup does not read back
    }

    let send: @MainActor ([UInt8]) async -> Reply
    let pause: @MainActor (Duration) async -> Void

    /// `backUp` must store the reply before anything is sent; false stops the test. `lowered` is called once the
    /// lower bass was sent.
    func run(hold: Duration, backUp: @MainActor ([UInt8]) -> Bool, lowered: @MainActor () -> Void) async -> Report {
        var report = Report()
        report.before = await readEQ()
        guard let before = report.before, await readEQ() == before, let frame = BES.bassTestFrame(of: before),
              BES.Guard.checkBassTest(frame, of: before), backUp(before) else { return report }
        report.sent = frame
        let reply = await send(frame)
        report.accepted = reply.accepted
        report.answer = reply.bytes
        lowered()
        report.during = await readEQ()
        await pause(hold)
        // Whatever happened above, the backup goes back.
        report.restoreAnswer = await writeBack(before)
        report.after = await readEQ()
        return report
    }

    /// Puts the backup back on a new connection. Writes only when the earbuds hold the backup with nothing but the
    /// two test bands changed, so a different pair or an EQ picked elsewhere meanwhile stays as it is.
    func restore(to backup: [UInt8]) async -> Restore {
        guard let now = await readEQ() else { return .unreadable }
        if now == backup { return .restored }
        guard BES.differsOnlyInTestBands(now, backup) else { return .otherEQ }
        _ = await writeBack(backup)
        return await readEQ() == backup ? .restored : .failed
    }

    private func writeBack(_ backup: [UInt8]) async -> [UInt8]? {
        guard let frame = BES.writeBackFrame(of: backup), BES.Guard.checkWriteBack(frame, of: backup) else { return nil }
        let answer = await send(frame).bytes
        await pause(.seconds(1))
        return answer
    }

    /// The custom EQ reply, asked for a second time when the first answer is no valid EQ.
    private func readEQ() async -> [UInt8]? {
        let frame = BES.Read.customEq.frame
        guard BES.Guard.check(frame) else { return nil }
        for _ in 0..<2 {
            if let bytes = await send(frame).bytes, BES.parseEQ(bytes) != nil, bytes[3] == 0x32 { return bytes }
        }
        return nil
    }
}
