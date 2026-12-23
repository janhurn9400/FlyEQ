@preconcurrency import CoreBluetooth
import Foundation

/// Read-only probe for BES2600 earbuds (HBluetooth, issue #13) over BLE GATT. Unlike Huilian/HR (classic SPP,
/// Mac/Android only), these buds publish a BLE GATT service, so this runs on iPhone too.
///
/// Finding the peripheral (issue #13 logs): the BES buds are connected to the system as a **classic audio** device,
/// and their control GATT is only reachable over BLE. CoreBluetooth does not list a classic-audio device under
/// `retrieveConnectedPeripherals(withServices:)` (that only returns peripherals already connected as BLE centrals),
/// so the old lookup found nothing. The buds do show up to a BLE **scan** (that is how the unknown-devices survey
/// discovered them and read the `01000100…` service), but the service UUID is not in their advertisement, so a
/// service-filtered scan misses them. So this probe: (1) tries `retrieveConnectedPeripherals` as a fast path, then
/// (2) scans broadly and picks the peripheral that either advertises the BES service or matches the expected name,
/// then connects to it.
///
/// It uses its own central (the audio link stays as it is), discovers the service, subscribes to the RX notify
/// characteristic, writes **only** the getter frames from `BES.Read` — each one checked against `BES.Guard` first —
/// collects the raw reply, and disconnects. It never writes a setter and never sends anything the guard does not
/// allow. Approved by the maintainer 2026-12-20 (docs/protocol.md → "BES2600 earbuds"). Not yet verified on real
/// BES hardware.
@MainActor
public final class BESReadProbe: NSObject {
    public enum ProbeError: Error, Sendable, Equatable {
        case bluetoothOff, unauthorized, bluetoothUnavailable
        case notFound        // no peripheral offering the BES service found (connected or by scan)
        case blocked         // a frame failed the guard (should never happen: only getters are sent)
    }

    /// One command and the raw bytes the buds answered with (nil = no answer within the timeout).
    public struct Answer: Sendable {
        public let read: BES.Read
        public let bytes: [UInt8]?
        /// Whether the reply's trailing CRC-8/MAXIM checks out (nil = no answer).
        public let crcOK: Bool?
    }

    /// What the probe read, for the report and the UI.
    public struct Result: Sendable {
        public let deviceName: String?
        public let answers: [Answer]
        public var gotAnyAnswer: Bool { answers.contains { $0.bytes != nil } }
    }

    private var central: CBCentralManager?
    private var current: CBPeripheral?
    private var tx: CBCharacteristic?
    private var rx: CBCharacteristic?
    private var replyBuffer: [UInt8] = []

    private var waiter: CheckedContinuation<Bool, Never>?
    private var waiterID = 0

    // Scan fallback: find the advertising BLE peripheral when it is not an already-connected BLE central.
    // The continuation returns only whether one was found; the peripheral itself (non-Sendable) is read from
    // `discovered` on the main actor afterwards, never sent across the continuation boundary.
    private var scanWaiter: CheckedContinuation<Bool, Never>?
    private var scanID = 0
    private var discovered: CBPeripheral?   // strong ref so the chosen peripheral is not released before `run`
    private var wantName: String?           // expected device name, to pick the right one out of a broad scan
    private var nameHit: CBPeripheral?      // a name match, used if nothing advertises the BES service in time

    override public init() { super.init() }

    private static let service = CBUUID(string: BES.serviceUUID)
    private static let txUUID = CBUUID(string: BES.txUUID)
    private static let rxUUID = CBUUID(string: BES.rxUUID)

    /// Finds the BES peripheral and runs the getter reads on it. `name` is the expected device name (from the
    /// unknown-earbuds report); it lets the scan fallback pick the right buds out of everything nearby.
    public func read(name: String? = nil, _ reads: [BES.Read] = BES.Read.allCases) async throws(ProbeError) -> Result {
        let central = try await poweredCentral()
        wantName = name
        // 1) Fast path: a peripheral already connected as a BLE central that offers the BES service.
        if let p = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
            return try await run(p, reads: reads)
        }
        // 2) The buds are connected as classic audio, so they are not in (1). Scan for the advertiser and connect.
        if let p = await scan(seconds: 12) {
            return try await run(p, reads: reads)
        }
        throw .notFound
    }

    /// Scans broadly (the BES service UUID is not in the advertisement) and returns the peripheral that advertises
    /// the BES service, or — failing that within the window — one whose name matches `wantName`. nil = none found.
    private func scan(seconds: Double) async -> CBPeripheral? {
        guard let central else { return nil }
        nameHit = nil
        discovered = nil
        scanID += 1
        let id = scanID
        let found = await withCheckedContinuation { c in
            scanWaiter = c
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard let self, self.scanID == id else { return }
                self.finishScan(self.nameHit)   // window closed: fall back to a name match if we saw one
            }
        }
        return found ? discovered : nil
    }

    private func finishScan(_ p: CBPeripheral?) {
        central?.stopScan()
        discovered = p
        let w = scanWaiter
        scanWaiter = nil
        w?.resume(returning: p != nil)
    }

    // MARK: Steps

    private func poweredCentral() async throws(ProbeError) -> CBCentralManager {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        guard let central else { throw .bluetoothUnavailable }
        if central.state != .poweredOn { _ = await wait(seconds: 15) {} }
        switch central.state {
        case .poweredOn: return central
        case .poweredOff: throw .bluetoothOff
        case .unauthorized: throw .unauthorized
        default: throw .bluetoothUnavailable
        }
    }

    private func run(_ p: CBPeripheral, reads: [BES.Read]) async throws(ProbeError) -> Result {
        guard let central else { throw .bluetoothUnavailable }
        p.delegate = self
        current = p
        tx = nil; rx = nil
        defer {
            if let rx { p.setNotifyValue(false, for: rx) }
            current = nil
            discovered = nil
            central.cancelPeripheralConnection(p)
        }

        if p.state != .connected {
            guard await wait(seconds: 10, { central.connect(p) }), p.state == .connected else { throw .notFound }
        }
        guard await wait(seconds: 10, { p.discoverServices([Self.service]) }),
              let service = p.services?.first(where: { $0.uuid == Self.service }) else { throw .notFound }
        guard await wait(seconds: 10, { p.discoverCharacteristics([Self.txUUID, Self.rxUUID], for: service) }) else {
            throw .notFound
        }
        let chars = service.characteristics ?? []
        tx = chars.first { $0.uuid == Self.txUUID }
        rx = chars.first { $0.uuid == Self.rxUUID }
        guard let tx, let rx else { throw .notFound }

        _ = await wait(seconds: 5) { p.setNotifyValue(true, for: rx) }

        let writeType: CBCharacteristicWriteType =
            tx.properties.contains(.write) ? .withResponse : .withoutResponse

        var answers: [Answer] = []
        for read in reads {
            let frame = read.frame
            // Belt and braces: only getters this class produces, but the guard decides, never the loop.
            guard BES.Guard.check(frame) else { throw .blocked }
            replyBuffer = []
            _ = await wait(seconds: 3) { p.writeValue(Data(frame), for: tx, type: writeType) }
            let reply = replyBuffer.isEmpty ? nil : replyBuffer
            answers.append(Answer(read: read, bytes: reply, crcOK: reply.map(BES.replyCRCValid)))
        }
        return Result(deviceName: p.name, answers: answers)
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
}

extension BESReadProbe: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard current == nil else { return }
        if central.state != .unknown, central.state != .resetting { finish(central.state == .poweredOn) }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanWaiter != nil else { return }
        let advertised = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        if advertised.contains(Self.service) {
            finishScan(peripheral)   // best match: it advertises the BES service — take it and stop scanning
            return
        }
        if let wantName,
           let seen = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String,
           seen == wantName {
            nameHit = nameHit ?? peripheral   // remember, but keep scanning in case a service-advertiser shows up
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === current else { return }
        finish(true)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === current else { return }
        finish(false)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral === current else { return }
        finish(false)
    }
}

extension BESReadProbe: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === current else { return }
        finish(error == nil)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === current else { return }
        finish(error == nil)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral === current, characteristic.uuid == Self.rxUUID else { return }
        finish(error == nil)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // The reply comes on the RX notify, not here; nothing to finish on a write ack.
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current, characteristic.uuid == Self.rxUUID,
              let value = characteristic.value, error == nil else { return }
        replyBuffer.append(contentsOf: value)
        // Finish as soon as one full A5-framed reply has arrived, including the trailing CRC byte
        // (total = A5 00 len = 3 + body + 1 CRC = 3 + length byte at offset 2).
        if replyBuffer.count >= 3, replyBuffer[0] == 0xA5, replyBuffer.count >= 3 + Int(replyBuffer[2]) {
            finish(true)
        }
    }
}
