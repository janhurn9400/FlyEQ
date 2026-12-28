/// Byte pipe to the RACE characteristics. CoreBluetooth in the app, a mock in tests.
@MainActor
public protocol RaceTransport: AnyObject {
    /// Called once the link is ready to send (notifications enabled).
    var onReady: (() -> Void)? { get set }
    /// Raw notification values (may hold partial or several frames).
    var onData: (([UInt8]) -> Void)? { get set }
    var onDisconnect: (() -> Void)? { get set }
    var isReady: Bool { get }

    /// Sends one complete frame. Implementations must refuse frames the guard does not allow.
    func write(_ frame: [UInt8]) throws(TransportError)

    /// Link details for the diagnostics report (packet size, split frames, write errors); nil when there are none.
    var linkInfo: String? { get }

    /// Set while the connected earbuds have a BES chip: they speak no RACE, `write` sends nothing then.
    var bes: BESControl? { get }
}

public extension RaceTransport {
    var linkInfo: String? { nil }
    var bes: BESControl? { nil }
}

public enum TransportError: Error, Equatable, Sendable {
    case notReady
    case blocked(String)
}
