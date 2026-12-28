import Foundation

/// One open connection to BES2600 earbuds as `BudsSession` uses it: battery, switches and the EQ. Knows nothing of
/// Bluetooth, so the tests and the demo run it against simulated earbuds. Every frame passes `BES.Guard` first.
@MainActor
public final class BESControl {
    public static let chipName = "BES2600"

    public let eq: BESEQ
    /// Switches this build may change; the rest is only shown.
    public let writable: Set<BES.Setting>
    public private(set) var state: BES.State?
    public private(set) var opened = BESEQ.Opened.unreadable
    /// The earbuds reported something changed (a press on the earbuds, a new battery level).
    var onChange: (() -> Void)?

    var onLog: ((LogEntry.Direction, String, [UInt8]) -> Void)?
    private var lastState: [UInt8]?

    private let send: @MainActor ([UInt8]) async -> BESEQ.Reply
    private var queue: Task<Void, Never>?

    /// `stored`/`store`: the backup of the earbuds' own EQ, kept by the app per pair.
    public init(writable: Set<BES.Setting> = [], stored: BESEQ.Backup?, store: @escaping @MainActor (BESEQ.Backup?) -> Bool,
                send: @escaping @MainActor ([UInt8]) async -> BESEQ.Reply) {
        self.writable = writable.filter(\.isApproved)
        self.send = send
        // The EQ sends through this object's queue; `weak` as it is owned by it.
        final class Box { weak var control: BESControl? }
        let box = Box()
        eq = BESEQ(stored: stored, store: store) { await box.control?.exchange($0) ?? .init(bytes: nil, accepted: nil) }
        box.control = self
    }

    /// Battery and switches, with the one getter that reports them all.
    @discardableResult
    func readState() async -> BES.State? {
        guard let reply = await exchange(BES.Read.supportedFunctions.frame).bytes, let new = BES.State(reply) else { return nil }
        // Asked every few seconds: only changes go into the log.
        if lastState != reply { onLog?(.rx, "BES state", reply) }
        lastState = reply
        state = new
        return new
    }

    /// One getter for the diagnostics report.
    func read(_ read: BES.Read) async -> [UInt8]? { await exchange(read.frame).bytes }

    /// Reads and backs up the EQ on the first call, later looks whether somebody else changed it.
    func readEQ() async {
        if eq.current == nil { opened = await eq.open() } else { await eq.recheck() }
    }

    /// An EQ that is backed up and that FlyEQ can build on.
    var hasEQ: Bool { eq.backup != nil && eq.current != nil }

    /// Changes one switch and reads it back. The value before is known (`state`), so it can always be set again.
    func set(_ setting: BES.Setting, _ value: UInt8, check: (BES.State) -> Bool) async throws {
        let frame = setting.frame(value)
        guard writable.contains(setting), BES.Guard.checkSetting(frame) else {
            throw BudsError.blocked("not tested on BES2600 yet")
        }
        guard state != nil else { throw BudsError.timeout }
        let reply = await exchange(frame)
        onLog?(.tx, "BES \(setting) → \(value)", frame)
        onLog?(.rx, reply.bytes == nil ? "BES no answer" : "BES answer", reply.bytes ?? [])
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(250)) }
            if let now = await readState(), check(now) { return }
        }
        throw reply.bytes == nil ? BudsError.timeout : BudsError.verificationFailed("Setting not applied")
    }

    /// Something came in unasked. `22`, `23`, `24`, `25`: a switch changed (Phoenix app); `21`: battery.
    func received(_ frame: [UInt8]) {
        guard frame.count > 3, (0x21...0x25).contains(frame[3]) else { return }
        onChange?()
    }

    /// One command after the other: the replies carry no number.
    private func exchange(_ frame: [UInt8]) async -> BESEQ.Reply {
        guard BES.Guard.allows(frame, original: eq.backup?.original) else {
            onLog?(.info, "BES frame blocked", frame)
            return .init(bytes: nil, accepted: nil)
        }
        let before = queue
        let task = Task { () async -> BESEQ.Reply in
            await before?.value
            return await self.send(frame)
        }
        queue = Task { _ = await task.value }
        return await task.value
    }
}

extension BES.EQ {
    /// The EQ as FlyEQ's factory tuning for these earbuds: what own EQs build on and what the curves show.
    var stockCurve: StockCurve {
        StockCurve(stages: peqBands.map { band in
            let (b0, b1, b2, a0, a1, a2) = AirohaPEQ.biquad(band, fs: 48000)
            return .init(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
        }, gain: pow(10, Double(min(gainLeft, gainRight)) / 20), sampleRate: 48000)
    }
}
