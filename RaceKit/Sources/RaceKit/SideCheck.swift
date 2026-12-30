/// Finds out why one side is quieter, one question after the other: rule out the device and the fit first, and only then
/// blame the headphones. "I don't know" never counts against anything. The order and the idea of turning the headphones
/// around come from the checkup of AirReps Studio.
public struct SideCheck: Equatable, Sendable {
    public enum Side: Sendable { case left, right }
    /// Where a tone sent to one side was heard.
    public enum Heard: CaseIterable, Sendable { case left, right, both, nowhere, unsure }
    public enum Louder: CaseIterable, Sendable { case left, right, same, unsure }
    public enum Balance: CaseIterable, Sendable { case middle, moved, unsure }
    public enum Elsewhere: CaseIterable, Sendable { case alsoThere, onlyHere, unsure }
    /// With the headphones on the other way round: is the quieter side at the other ear now, or at the same one?
    public enum Turned: CaseIterable, Sendable { case otherEar, sameEar, unsure }

    public enum Question: Equatable, Sendable { case hearLeft, hearRight, louder, balance, elsewhere, turned }
    public enum Verdict: Equatable, Sendable {
        /// Both sides play, equally loud.
        case fine
        case mono, swapped
        case balance
        /// Only with this device.
        case device
        /// The quiet stays at the same ear.
        case ear
        case quietCup(Side), silentCup(Side), silent
        case unclear
    }

    public var left: Heard?, right: Heard?
    public var louder: Louder?
    public var balance: Balance?
    public var elsewhere: Elsewhere?
    public var turned: Turned?

    public init() {}

    public enum Next: Equatable, Sendable { case ask(Question), done(Verdict) }

    public var next: Next {
        guard let left else { return .ask(.hearLeft) }
        guard let right else { return .ask(.hearRight) }
        switch (left, right) {
        case (.unsure, _), (_, .unsure): return .done(.unclear)
        case (.nowhere, .nowhere): return .done(.silent)
        case (.right, .left): return .done(.swapped)
        case (.both, .both): return .done(.mono)
        case (.left, .right): break
        case (.nowhere, .right): return device(then: .silentCup(.left))
        case (.left, .nowhere): return device(then: .silentCup(.right))
        default: return .done(.unclear)
        }
        guard let louder else { return .ask(.louder) }
        switch louder {
        case .same: return .done(.fine)
        case .unsure: return .done(.unclear)
        case .left, .right: break
        }
        if case .ask(let q) = device(then: .unclear) { return .ask(q) }
        if case .done(let v) = device(then: .fine), v != .fine { return .done(v) }
        guard let turned else { return .ask(.turned) }
        switch turned {
        case .sameEar: return .done(.ear)
        case .unsure: return .done(.unclear)
        // Blames the cup only when nothing before was left open.
        case .otherEar: return .done(balance == .middle && elsewhere == .alsoThere ? .quietCup(louder == .left ? .right : .left) : .unclear)
        }
    }

    /// The device's own reasons; `verdict` once they are ruled out.
    private func device(then verdict: Verdict) -> Next {
        guard let balance else { return .ask(.balance) }
        if balance == .moved { return .done(.balance) }
        guard let elsewhere else { return .ask(.elsewhere) }
        if elsewhere == .onlyHere { return .done(.device) }
        if case .silentCup = verdict, balance == .unsure || elsewhere == .unsure { return .done(.unclear) }
        return .done(verdict)
    }
}
