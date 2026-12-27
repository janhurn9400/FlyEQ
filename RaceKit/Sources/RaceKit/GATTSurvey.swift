@preconcurrency import CoreBluetooth
import Foundation

/// Read-only look at earbuds that do not speak RACE: which GATT services and characteristics they offer.
///
/// Uses its own central, separate from `CoreBluetoothLink`. Per device it connects (an app-level connection; the
/// audio link stays as it is), discovers services and characteristics, reads only the standard Device Information
/// strings, and disconnects again. It never writes, never subscribes to notifications and never reads any other
/// characteristic. Nothing here goes through RACE or the `OutgoingGuard`, because nothing is sent but GATT discovery.
@MainActor
public final class GATTSurvey: NSObject {
    /// Services to ask the system for connected peripherals (`retrieveConnectedPeripherals` needs at least one that
    /// the device has): standard ones that most earbuds offer, LE Audio, and vendor services of common earbud chips.
    public static let knownServices: [CBUUID] = [
        "1800", "1801", "180A", "180F", "1812", "184E", "1850", "1844", "FE2C",
        "AE00", "AE30", "FD2D", "FDF0",
    ].map { CBUUID(string: $0) } + [CoreBluetoothLink.serviceUUID, CBUUID(string: UnknownDevice.starFunService)]

    /// Device Information Service and the characteristics read from it. Serial number (2A25) and System ID (2A23,
    /// often derived from the address) are left out on purpose.
    static let deviceInfoService = CBUUID(string: "180A")
    static let deviceInfoFields: [CBUUID: String] = [
        CBUUID(string: "2A29"): "manufacturer", CBUUID(string: "2A24"): "model",
        CBUUID(string: "2A26"): "firmware", CBUUID(string: "2A27"): "hardware",
        CBUUID(string: "2A28"): "software", CBUUID(string: "2A50"): "pnpId",
    ]

    /// A device seen in a scan, for the user to pick.
    public struct ScanHit: Identifiable, Sendable {
        public let id: UUID
        public var device: UnknownDevice
    }

    public enum SurveyError: Error, Sendable, Equatable {
        case bluetoothOff
        case unauthorized
        case bluetoothUnavailable
    }

    private var central: CBCentralManager?
    private var scanned: [UUID: (CBPeripheral, UnknownDevice)] = [:]
    private var deviceInfo: [String: String] = [:]
    private var lastError: String?
    private var pending = 0
    /// The peripheral being inspected; callbacks for any other (a late disconnect of the previous one) are ignored.
    private var current: CBPeripheral?

    private var waiter: CheckedContinuation<Bool, Never>?
    private var waiterID = 0

    override public init() { super.init() }

    // MARK: Public

    /// Peripherals connected to the system that offer one of `knownServices`, each inspected.
    public func connectedDevices() async throws(SurveyError) -> [UnknownDevice] {
        let central = try await poweredCentral()
        var seen = Set<UUID>()
        let peripherals = central.retrieveConnectedPeripherals(withServices: Self.knownServices)
            .filter { seen.insert($0.identifier).inserted }
        var result: [UnknownDevice] = []
        for p in peripherals {
            result.append(await inspect(p, base: UnknownDevice(name: p.name, source: "connected", connected: true)))
        }
        return result
    }

    /// Scans for advertising devices for `seconds`. Named devices and AirPods-like ones (Apple proximity-pairing
    /// advertisement, as Huilian and other clones send it, often without a name) come back, Huilian ones first, then
    /// strongest first; nothing is connected. The user picks which ones to `inspect`.
    public func scan(seconds: Double) async throws(SurveyError) -> [ScanHit] {
        let central = try await poweredCentral()
        scanned = [:]
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        try? await Task.sleep(for: .seconds(seconds))
        central.stopScan()
        return scanned.map { ScanHit(id: $0.key, device: $0.value.1) }
            .filter { $0.device.name?.isEmpty == false || Self.isProximityPairing($0.device.manufacturerData) }
            .sorted {
                let a = $0.device.guess == "huilian", b = $1.device.guess == "huilian"
                return a == b ? ($0.device.rssi ?? -127) > ($1.device.rssi ?? -127) : a
            }
    }

    /// Connects to the picked scan hits and lists their services (read only).
    public func inspect(_ ids: [UUID]) async -> [UnknownDevice] {
        var result: [UnknownDevice] = []
        for id in ids {
            guard let (p, base) = scanned[id] else { continue }
            result.append(await inspect(p, base: base))
        }
        return result
    }

    // MARK: Steps

    private func poweredCentral() async throws(SurveyError) -> CBCentralManager {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        }
        guard let central else { throw .bluetoothUnavailable }
        if central.state != .poweredOn {
            _ = await wait(seconds: 15) {}  // the first time, the permission prompt may be open
        }
        switch central.state {
        case .poweredOn: return central
        case .poweredOff: throw .bluetoothOff
        case .unauthorized: throw .unauthorized
        default: throw .bluetoothUnavailable
        }
    }

    private func inspect(_ p: CBPeripheral, base: UnknownDevice) async -> UnknownDevice {
        guard let central else { return base }
        var device = base
        lastError = nil
        deviceInfo = [:]
        p.delegate = self
        current = p
        defer {
            current = nil
            central.cancelPeripheralConnection(p)
        }

        if p.state != .connected {
            guard await wait(seconds: 10, { central.connect(p) }), p.state == .connected else {
                device.error = lastError ?? "Could not connect (timeout)"
                return device
            }
        }
        guard await wait(seconds: 10, { p.discoverServices(nil) }) else {
            device.error = lastError ?? "Services not found (timeout)"
            return device
        }
        let services = p.services ?? []
        if !services.isEmpty {
            pending = services.count
            if !(await wait(seconds: 10, { for s in services { p.discoverCharacteristics(nil, for: s) } })) {
                device.error = "Characteristics incomplete (timeout)"
            }
        }
        // Device Information strings: the only values read, and only the fields listed above.
        let infoChars = services.first { $0.uuid == Self.deviceInfoService }?.characteristics?
            .filter { Self.deviceInfoFields[$0.uuid] != nil && $0.properties.contains(.read) } ?? []
        if !infoChars.isEmpty {
            pending = infoChars.count
            _ = await wait(seconds: 5) { for c in infoChars { p.readValue(for: c) } }
        }

        device.services = services.map { s in
            GATTService(uuid: UnknownDevice.normalizedUUID(s.uuid.uuidString), primary: s.isPrimary,
                        characteristics: (s.characteristics ?? []).map {
                            GATTCharacteristic(uuid: UnknownDevice.normalizedUUID($0.uuid.uuidString),
                                               properties: GATTCharacteristic.propertyNames($0.properties.rawValue))
                        })
        }
        device.race = device.race || services.contains { $0.uuid == CoreBluetoothLink.serviceUUID }
        device.guess = UnknownDevice.gattGuess(services: device.services, uuids: device.uuids, name: device.name)
        if !deviceInfo.isEmpty { device.deviceInfo = deviceInfo }
        if device.name == nil { device.name = p.name }
        return device
    }

    /// Runs `start` and waits until a callback calls `finish`, or the time runs out (returns false).
    private func wait(seconds: Double, _ start: () -> Void) async -> Bool {
        finish(false)
        waiterID += 1
        let id = waiterID
        return await withCheckedContinuation { c in
            waiter = c
            start()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard let self, self.waiterID == id else { return }
                self.finish(false)
            }
        }
    }

    private func finish(_ ok: Bool) {
        let w = waiter
        waiter = nil
        w?.resume(returning: ok)
    }

    /// Apple company ID `4C 00` followed by Continuity type `07` (proximity pairing): what AirPods and their clones send.
    static func isProximityPairing(_ manufacturerHex: String?) -> Bool {
        manufacturerHex?.hasPrefix("4C 00 07") == true
    }

    private static func hex(_ data: Data) -> String { data.map { String(format: "%02X", $0) }.joined(separator: " ") }
}

extension GATTSurvey: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard current == nil else { return }
        if central.state != .unknown, central.state != .resetting { finish(central.state == .poweredOn) }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            .map { UnknownDevice.normalizedUUID($0.uuidString) }
        let manufacturer = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map(Self.hex)
        let rssi = RSSI.intValue == 127 ? nil : RSSI.intValue
        var device = scanned[peripheral.identifier]?.1
            ?? UnknownDevice(name: nil, source: "scan", connected: false)
        device.name = name ?? device.name
        if !uuids.isEmpty { device.uuids = uuids }
        device.manufacturerData = manufacturer ?? device.manufacturerData
        device.rssi = rssi ?? device.rssi
        device.race = uuids.contains { UnknownDevice.raceUUIDs.contains($0) }
        device.guess = UnknownDevice.gattGuess(services: nil, uuids: device.uuids, name: device.name)
        scanned[peripheral.identifier] = (peripheral, device)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === current else { return }
        finish(true)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === current else { return }
        lastError = error?.localizedDescription ?? "Connection refused"
        finish(false)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral === current else { return }
        if let error { lastError = error.localizedDescription }
        finish(false)
    }
}

extension GATTSurvey: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === current else { return }
        if let error { lastError = error.localizedDescription }
        finish(error == nil)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === current else { return }
        pending -= 1
        if pending <= 0 { finish(true) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current else { return }
        if let field = Self.deviceInfoFields[characteristic.uuid], let value = characteristic.value, error == nil {
            deviceInfo[field] = field == "pnpId"
                ? Self.hex(value)
                : String(decoding: value, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        }
        pending -= 1
        if pending <= 0 { finish(true) }
    }
}
