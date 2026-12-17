/// A RACE link the app keeps up by itself: `CoreBluetoothLink` (GATT, iOS and Mac) or, on the Mac, `MacRaceLink`
/// (GATT first, classic RFCOMM when GATT finds nothing).
@MainActor
public protocol RaceLink: RaceTransport {
    var state: CoreBluetoothLink.State { get }
    var onStateChange: ((CoreBluetoothLink.State) -> Void)? { get set }
    /// Start connecting and keep the link up.
    func start()
    /// Try again right now (the user pressed refresh).
    func reconnect()
    func stop()
}

extension CoreBluetoothLink: RaceLink {}
