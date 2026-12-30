import Foundation

/// The Max V3 TB use a new music limiter only after a restart, and they restart in their case. This leads through it: put
/// them in, wait, take them out, then look at what they hold. The steps follow the connection, so nobody has to say
/// what they did. Mirror of RestartGuide.kt.
public struct RestartGuide: Equatable, Sendable {
    public enum Result: Equatable, Sendable {
        /// Restarted, and both cups hold what was written.
        case active
        /// Restarted, but they hold something else.
        case missing
        /// Only one of the two cups holds it.
        case oneCup
        /// Restarted, but they did not say what they hold.
        case unread
    }

    public enum Step: Equatable, Sendable {
        case putIn
        /// They are gone, so they lie in the case.
        case waiting(until: Date)
        case takeOut
        case checking
        case done(Result)
    }

    /// How long they stay in the case. Chosen by the maintainer, not measured: they are gone at once, but may need a moment to switch off.
    public static let wait: TimeInterval = 20

    /// The bass fix was written; false: the factory values.
    public let fixed: Bool
    public private(set) var step: Step
    /// They came back before the time was over, so it starts again.
    public private(set) var tooEarly = false

    public init(fixed: Bool, connected: Bool, at now: Date) {
        self.fixed = fixed
        step = connected ? .putIn : .waiting(until: now.addingTimeInterval(Self.wait))
    }

    /// The connection came or went, or time passed. Harmless to call with nothing new.
    public mutating func update(connected: Bool, at now: Date) {
        switch step {
        case .putIn where !connected:
            tooEarly = false
            step = .waiting(until: now.addingTimeInterval(Self.wait))
        case .waiting(let end) where now >= end: step = connected ? .checking : .takeOut
        case .waiting where connected:
            tooEarly = true
            step = .putIn
        case .takeOut where connected: step = .checking
        case .checking where !connected, .done(.unread) where !connected: step = .takeOut
        default: break
        }
    }

    /// What both cups hold, read after the restart; nil: they did not answer. A reading from before it does not count.
    public mutating func read(_ state: MusicLimiterFix.State?) {
        guard step == .checking || step == .done(.unread) else { return }
        let result: Result = switch state {
        case .fixed: fixed ? .active : .missing
        case .original: fixed ? .missing : .active
        case .mixed: .oneCup
        case .unknown: .missing
        case .oneCupMissing, nil: .unread
        }
        step = .done(result)
    }
}
