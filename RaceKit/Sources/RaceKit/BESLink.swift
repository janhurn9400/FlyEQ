@preconcurrency import CoreBluetooth
import Foundation

/// The app's own connection to BES2600 earbuds (BLE GATT). They connect to the phone or Mac as classic headphones;
/// their control service sits on a second, advertising Bluetooth device without its UUID in the advertisement (issue
/// #13). Earbuds FlyEQ knows are connected by their identifier as soon as they show up. New ones are looked for by
/// name, and only while `mayScan` says so. Everything sent passes `BES.Guard` in `BESControl`.
@MainActor
public final class BESLink: NSObject {
    public private(set) var control: BESControl?
    public private(set) var name: String?
    public var deviceID: String? { control == nil ? nil : current.map { "ble:" + $0.identifier.uuidString } }
    public var isReady: Bool { control != nil }

    /// Identifiers of earbuds that were connected before.
    public var known: () -> [UUID] = { [] }
    /// New earbuds may be looked for (e.g. only while sound goes to a Bluetooth device).
    public var mayScan: () -> Bool = { false }
    /// The saved EQ of the earbuds with this `deviceID`, and where to keep it.
    public var stored: (String) -> BESEQ.Backup? = { _ in nil }
    public var store: (String, BESEQ.Backup?) -> Bool = { _, _ in false }
    var onReady: (() -> Void)?
    var onLost: (() -> Void)?

    private let writable: Set<BES.Setting>
    private let masksCommands: Bool
    private var maskKey: UInt8 = 0
    private var central: CBCentralManager?
    private var wanted = false
    private var search: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    /// Known earbuds waiting to show up; CoreBluetooth connects them without a scan.
    private var pending: [CBPeripheral] = []
    private var hits: [UUID: (peripheral: CBPeripheral, rssi: Int)] = [:]
    private var rejected: Set<UUID> = []       // connected once, no BES service
    private var current: CBPeripheral?
    private var tx: CBCharacteristic?
    private var rx: CBCharacteristic?
    private var channel: BESChannel?
    private var accepted: Bool?

    private static let service = CBUUID(string: BES.serviceUUID)
    private static let txUUID = CBUUID(string: BES.txUUID)
    private static let rxUUID = CBUUID(string: BES.rxUUID)
    private static let names = CloneModels.all.filter { $0.guess == "bes" }.flatMap(\.bluetoothNames).map { $0.lowercased() }
    /// New earbuds have to be close: somebody else's pair may be in the same room.
    private static let minimumRSSI = -70

    public init(writable: Set<BES.Setting> = [], masksCommands: Bool = false) {
        self.writable = writable
        self.masksCommands = masksCommands
        super.init()
    }

    func start() {
        guard !wanted else { return }
        wanted = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else {
            look()
        }
    }

    func stop() {
        wanted = false
        rejected = []
        let old = current
        drop()
        if let old { central?.cancelPeripheralConnection(old) }
    }

    /// Look again right now (the user pressed refresh).
    func reconnect() {
        guard wanted, current == nil else { return }
        look()
    }

    // MARK: Finding

    private func look() {
        search?.cancel()
        search = Task { [weak self] in
            var round = 0
            while !Task.isCancelled {
                guard let self, self.wanted, self.current == nil, let central = self.central, central.state == .poweredOn else { return }
                if let p = central.retrieveConnectedPeripherals(withServices: [Self.service]).first(where: { !self.rejected.contains($0.identifier) }) {
                    return self.connect(p)
                }
                for p in central.retrievePeripherals(withIdentifiers: self.known())
                where !self.rejected.contains(p.identifier) && !self.pending.contains(where: { $0 === p }) {
                    self.pending.append(p)
                    central.connect(p)
                }
                if self.mayScan() {
                    self.hits = [:]
                    central.scanForPeripherals(withServices: nil)
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    central.stopScan()
                    if self.current == nil, let best = self.hits.values.max(by: { $0.rssi < $1.rssi }) {
                        return self.connect(best.peripheral)
                    }
                }
                // Other headphones may be playing: after a minute or so look rarely, to save battery.
                round += 1
                try? await Task.sleep(for: .seconds(round < 4 ? 15 : 120))
            }
        }
    }

    private func connect(_ p: CBPeripheral) {
        take(p)
        central?.connect(p)
    }

    /// `p` is the one now: the search ends, other waiting earbuds are let go.
    private func take(_ p: CBPeripheral) {
        search?.cancel()
        central?.stopScan()
        for other in pending where other !== p { central?.cancelPeripheralConnection(other) }
        pending = []
        hits = [:]
        current = p
        p.delegate = self
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, self.current === p, self.control == nil else { return }
            self.giveUp(p)
        }
    }

    private func giveUp(_ p: CBPeripheral, notBES: Bool = false) {
        if notBES { rejected.insert(p.identifier) }
        drop()
        central?.cancelPeripheralConnection(p)
        look()
    }

    /// Forgets the connection and everything that waits for one.
    private func drop() {
        search?.cancel()
        watchdog?.cancel()
        if central?.state == .poweredOn {
            central?.stopScan()
            for p in pending { central?.cancelPeripheralConnection(p) }
        }
        pending = []
        if let channel { maskKey = channel.key }
        channel?.close()
        channel = nil
        current = nil
        tx = nil
        rx = nil
        name = nil
        let wasReady = control != nil
        control = nil
        if wasReady { onLost?() }
    }

    private func becomeReady(_ p: CBPeripheral) {
        guard control == nil, let tx else { return }
        watchdog?.cancel()
        let type: CBCharacteristicWriteType = tx.properties.contains(.write) ? .withResponse : .withoutResponse
        let channel = BESChannel(key: maskKey, masksCommands: masksCommands) { p.writeValue(Data($0), for: tx, type: type) }
        self.channel = channel
        let id = "ble:" + p.identifier.uuidString
        let control = BESControl(writable: writable, stored: stored(id), store: { [weak self] in self?.store(id, $0) ?? false }) {
            [weak self] frame in
            guard let self, self.channel === channel, p.state == .connected else { return .init(bytes: nil, accepted: nil) }
            self.accepted = nil
            let bytes = await channel.exchange(frame)
            return .init(bytes: bytes, accepted: self.accepted)
        }
        channel.onPush = { [weak control] in control?.received($0) }
        self.control = control
        name = p.name ?? "BES2600"
        onReady?()
    }
}

extension BESLink: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { if wanted { look() } } else { drop() }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advertised = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let name = (peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? "").lowercased()
        // 127: signal strength not available.
        guard current == nil, !rejected.contains(peripheral.identifier), RSSI.intValue != 127, RSSI.intValue >= Self.minimumRSSI,
              advertised.contains(Self.service) || Self.names.contains(where: name.hasPrefix) else { return }
        hits[peripheral.identifier] = (peripheral, RSSI.intValue)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if current == nil, wanted, pending.contains(where: { $0 === peripheral }) { take(peripheral) }
        guard peripheral === current else { return central.cancelPeripheralConnection(peripheral) }
        peripheral.discoverServices([Self.service])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        pending.removeAll { $0 === peripheral }     // the next look asks for it again
        if peripheral === current { giveUp(peripheral) }
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === current else { return }
        drop()
        if wanted { look() }
    }
}

extension BESLink: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === current else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            return giveUp(peripheral, notBES: error == nil)
        }
        peripheral.discoverCharacteristics([Self.txUUID, Self.rxUUID], for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === current else { return }
        tx = service.characteristics?.first { $0.uuid == Self.txUUID }
        rx = service.characteristics?.first { $0.uuid == Self.rxUUID }
        guard tx != nil, let rx else { return giveUp(peripheral, notBES: error == nil) }
        peripheral.setNotifyValue(true, for: rx)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current, characteristic.uuid == Self.rxUUID else { return }
        guard characteristic.isNotifying, error == nil else {
            if control == nil { giveUp(peripheral) }
            return
        }
        becomeReady(peripheral)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current, characteristic.uuid == Self.txUUID else { return }
        accepted = error == nil
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current, characteristic.uuid == Self.rxUUID, let value = characteristic.value, error == nil else { return }
        channel?.receive([UInt8](value))
    }
}
