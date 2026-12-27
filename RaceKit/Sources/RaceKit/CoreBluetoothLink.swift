@preconcurrency import CoreBluetooth
import Foundation

/// CoreBluetooth transport for the RACE GATT service.
///
/// The buds are usually already connected to the system for audio and then do
/// not advertise. They are found with `retrieveConnectedPeripherals(withServices:)`
/// (verified on macOS 2026-12-03); scanning is only the fallback.
@MainActor
public final class CoreBluetoothLink: NSObject, RaceTransport {
    public static let serviceUUID = CBUUID(string: "5052494D-2DAB-0341-6972-6F6861424C45")
    public static let txUUID = CBUUID(string: "43484152-2DAB-3241-6972-6F6861424C45")
    public static let rxUUID = CBUUID(string: "43484152-2DAB-3141-6972-6F6861424C45")

    public enum State: Equatable, Sendable {
        case idle
        case bluetoothOff
        case unauthorized
        case unsupported
        case searching
        case connecting(String)
        case ready(String)
        case disconnected
    }

    public private(set) var state: State = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?
    public var onReady: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onDisconnect: (() -> Void)?
    public var isReady: Bool { if case .ready = state { true } else { false } }
    public var deviceID: String? { isReady ? peripheral.map { "ble:" + $0.identifier.uuidString } : nil }

    /// Seconds between reconnect attempts after the link dropped.
    public var reconnectDelay: TimeInterval = 3

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var tx: CBCharacteristic?
    private var rx: CBCharacteristic?
    private var wanted = false
    private var reconnectTask: Task<Void, Never>?
    /// Ends an attempt that never completes: CoreBluetooth's own connect has no time limit, so earbuds that are gone
    /// (or a pair the system restored while another one is in use) would block every other connection.
    private var watchdog: Task<Void, Never>?
    static let connectLimit: TimeInterval = 15
    /// iOS: lets the system keep the link while the app is suspended or was terminated, and hand it back on relaunch
    /// (e.g. when a widget button wakes the app), so no new search and connect is needed.
    private let restoreIdentifier: String?
    /// The buds the system handed back on relaunch; picked up once Bluetooth is powered on.
    private var restored: CBPeripheral?

    public init(restoreIdentifier: String? = nil) {
        self.restoreIdentifier = restoreIdentifier
        super.init()
    }

    /// Start connecting and keep the link up (reconnects automatically).
    public func start() {
        wanted = true
        if central == nil {
            var options: [String: Any] = [:]
            #if os(iOS)
            if let restoreIdentifier { options[CBCentralManagerOptionRestoreIdentifierKey] = restoreIdentifier }
            #endif
            central = CBCentralManager(delegate: self, queue: .main, options: options)  // triggers the permission prompt
        } else {
            connectIfPossible()
        }
    }

    /// Try to connect right now (e.g. the user pressed refresh): drops a half-open attempt and asks the system again.
    public func reconnect() {
        guard !isReady else { return }
        wanted = true
        guard let central else { start(); return }
        reconnectTask?.cancel()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        reset()
        connectIfPossible()
    }

    public func stop() {
        wanted = false
        reconnectTask?.cancel()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        reset()
        state = .idle
    }

    public func write(_ frame: [UInt8]) throws(TransportError) {
        let verdict = OutgoingGuard.check(frame)
        guard verdict.allowed else { throw .blocked(verdict.reason) }
        guard isReady, let p = peripheral, let tx else { throw .notReady }
        // Short frames (everything but a custom EQ) go in one write, without response where the characteristic
        // allows it. A long frame is cut into pieces of at most `Self.piece` bytes, written with response so
        // CoreBluetooth sends them one at a time, as the Airoha SDK writes (`H4Transport` splits by MTU, writes use
        // WRITE_TYPE_DEFAULT): the buds put the RACE frame back together from its length.
        // Why: the Max V3 TB (AB1562E) never answered a 433-byte custom EQ sent as one 512-byte-capable write, while
        // a 73-byte one was acked (reports 7 and 8, 2026-12-12).
        let packet = p.maximumWriteValueLength(for: .withoutResponse)
        if frame.count <= min(packet, Self.piece) {
            let type: CBCharacteristicWriteType =
                tx.properties.contains(.writeWithoutResponse) || !tx.properties.contains(.write)
                    ? .withoutResponse : .withResponse
            p.writeValue(Data(frame), for: tx, type: type)
            return
        }
        let type: CBCharacteristicWriteType = tx.properties.contains(.write) ? .withResponse : .withoutResponse
        let size = max(20, min(packet, Self.piece))
        var at = 0
        while at < frame.count {
            let end = min(at + size, frame.count)
            p.writeValue(Data(frame[at..<end]), for: tx, type: type)
            at = end
        }
        splitFrames += 1
    }

    /// Largest piece of a long frame. The Max V3 TB acked a 73-byte frame and dropped a 433-byte one; where its
    /// limit lies in between is unknown, so the pieces stay small.
    static let piece = 160

    /// Frames sent in pieces since the link came up, and the last write error CoreBluetooth reported.
    private var splitFrames = 0
    private var lastWriteError: String?

    public var linkInfo: String? {
        guard let p = peripheral else { return nil }
        var parts = ["packet \(p.maximumWriteValueLength(for: .withoutResponse)) bytes",
                     "with response \(p.maximumWriteValueLength(for: .withResponse)) bytes",
                     "split frames \(splitFrames)"]
        if let lastWriteError { parts.append("last write error: \(lastWriteError)") }
        return parts.joined(separator: ", ")
    }

    // MARK: - Connection flow

    private func connectIfPossible() {
        guard wanted, let central, central.state == .poweredOn, peripheral == nil else { return }
        if let p = restored {
            restored = nil
            adopt(p)
            return
        }
        if let known = central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID]).first {
            connect(known)
        } else {
            state = .searching
            if !central.isScanning { central.scanForPeripherals(withServices: [Self.serviceUUID]) }
            // Buds connected for audio do not advertise, so the scan alone may never find them
            // (e.g. another app held the control channel at start). Keep asking the system.
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self, reconnectDelay] in
            try? await Task.sleep(for: .seconds(reconnectDelay))
            guard !Task.isCancelled else { return }
            self?.connectIfPossible()
        }
    }

    private func connect(_ p: CBPeripheral) {
        reconnectTask?.cancel()
        central?.stopScan()
        peripheral = p
        p.delegate = self
        state = .connecting(p.name ?? "Earbuds")
        watch()
        central?.connect(p)
    }

    private func watch() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.connectLimit))
            guard !Task.isCancelled, let self, !self.isReady, let p = self.peripheral else { return }
            self.central?.cancelPeripheralConnection(p)
            self.linkLost()  // its late callbacks are ignored, the retry asks the system again
        }
    }

    private func becomeReady(_ p: CBPeripheral) {
        guard !isReady else { return }
        watchdog?.cancel()
        state = .ready(p.name ?? "Earbuds")
        onReady?()
    }

    /// Takes over a peripheral the system restored: a connected one only needs its (cached) services and the
    /// notification switched on again, which is much faster than connecting anew.
    private func adopt(_ p: CBPeripheral) {
        guard p.state == .connected else { connect(p); return }
        reconnectTask?.cancel()
        central?.stopScan()
        peripheral = p
        p.delegate = self
        state = .connecting(p.name ?? "Earbuds")
        watch()
        if let service = p.services?.first(where: { $0.uuid == Self.serviceUUID }), service.characteristics != nil {
            self.peripheral(p, didDiscoverCharacteristicsFor: service, error: nil)
        } else {
            p.discoverServices([Self.serviceUUID])
        }
    }

    private func reset() {
        watchdog?.cancel()
        peripheral = nil
        tx = nil
        rx = nil
        splitFrames = 0
        lastWriteError = nil
    }

    /// The link is gone without a disconnect callback (Bluetooth off, permission revoked).
    private func dropLink() {
        let wasReady = isReady
        reconnectTask?.cancel()
        reset()
        if wasReady { onDisconnect?() }
    }

    private func linkLost() {
        let wasReady = isReady
        reset()
        state = .disconnected
        if wasReady { onDisconnect?() }
        guard wanted else { return }
        scheduleRetry()
    }
}

extension CoreBluetoothLink: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: connectIfPossible()
        // CoreBluetooth sends no disconnect for these; tell the session, or it would think it is still connected.
        case .poweredOff: dropLink(); state = .bluetoothOff
        case .unauthorized: dropLink(); state = .unauthorized
        case .unsupported: dropLink(); state = .unsupported
        case .resetting: dropLink(); state = .disconnected
        default: break
        }
    }

    #if os(iOS)
    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        restored = peripherals.first { $0.state == .connected } ?? peripherals.first
    }
    #endif

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard self.peripheral == nil else { return }
        connect(peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        peripheral.discoverServices([Self.serviceUUID])
    }

    // Only for the current peripheral: a late callback of a cancelled attempt must not drop the new one.
    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        linkLost()
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral === self.peripheral else { return }
        linkLost()
    }
}

extension CoreBluetoothLink: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral else { return }
        let chars = service.characteristics ?? []
        tx = chars.first { $0.uuid == Self.txUUID }
            ?? chars.first { $0.properties.contains(.writeWithoutResponse) || $0.properties.contains(.write) }
        rx = chars.first { $0.uuid == Self.rxUUID } ?? chars.first { $0.properties.contains(.notify) }
        guard let rx, tx != nil else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        if rx.isNotifying {
            // Restored link: notifications are still on, so there may be no further callback.
            becomeReady(peripheral)
        } else {
            peripheral.setNotifyValue(true, for: rx)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral === self.peripheral, characteristic.uuid == rx?.uuid else { return }
        guard characteristic.isNotifying, error == nil else {
            // Nothing would ever arrive on this link: drop it, the disconnect starts the next attempt.
            if !isReady { central?.cancelPeripheralConnection(peripheral) }
            return
        }
        becomeReady(peripheral)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { lastWriteError = error.localizedDescription }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, characteristic.uuid == rx?.uuid, let value = characteristic.value else { return }
        onData?([UInt8](value))
    }
}
