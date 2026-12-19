/// A RACE link the app keeps up by itself: `CoreBluetoothLink` (GATT, iOS and Mac) or, on the Mac, `MacRaceLink`
/// (GATT first, classic RFCOMM when GATT finds nothing).
@MainActor
public protocol RaceLink: RaceTransport {
    var state: CoreBluetoothLink.State { get }
    var onStateChange: ((CoreBluetoothLink.State) -> Void)? { get set }
    /// Identifies the connected earbuds on this device (CoreBluetooth's peripheral UUID, or the Bluetooth address
    /// over RFCOMM); nil while nothing is connected. Differs between devices and between GATT and RFCOMM.
    var deviceID: String? { get }
    /// Start connecting and keep the link up.
    func start()
    /// Try again right now (the user pressed refresh).
    func reconnect()
    func stop()
}

extension CoreBluetoothLink: RaceLink {}
