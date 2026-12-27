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
/// collects the raw reply, and disconnects. Approved by the maintainer 2026-12-20 (docs/protocol.md → "BES2600
/// earbuds"), answered by real earbuds 2026-12-26. The only write is `writeBackEQ`: the custom EQ just read,
/// unchanged. Nothing goes out that the guard does not allow.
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
    private var writeAccepted: Bool?        // the Bluetooth acknowledgement of the last write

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
    ///
    /// `identifiers` are peripherals the GATT survey already discovered (its scan hits). The BES control GATT does
    /// not put its service UUID in the advertisement and its BLE name (e.g. "CsPro2 Hyb") differs from the connected
    /// audio name, so a service- or name-filtered scan misses it — but the survey saw it and knows its identifier.
    /// `retrievePeripherals(withIdentifiers:)` works across centrals of the same app, so we can reach exactly that
    /// peripheral here. Each candidate is tried and kept only if it actually offers the BES service.
    public func read(name: String? = nil, identifiers: [UUID] = [],
                     _ reads: [BES.Read] = BES.Read.allCases) async throws(ProbeError) -> Result {
        try await reach(name: name, identifiers: identifiers) { () async throws(ProbeError) -> Result in
            var answers: [Answer] = []
            for read in reads {
                let reply = try await self.ask(read)
                answers.append(Answer(read: read, bytes: reply, crcOK: reply.map(BES.replyCRCValid)))
            }
            return Result(deviceName: self.current?.name, answers: answers)
        }
    }

    /// Finds the earbuds, connects, runs `work` on the open channel and disconnects again.
    private func reach<T: Sendable>(name: String?, identifiers: [UUID],
                                    _ work: @MainActor () async throws(ProbeError) -> T) async throws(ProbeError) -> T {
        let central = try await poweredCentral()
        wantName = name
        // 1) Fast path: a peripheral already connected as a BLE central that offers the BES service.
        for p in central.retrieveConnectedPeripherals(withServices: [Self.service]) {
            if let r = try await attempt(p, work) { return r }
        }
        // 2) Peripherals the survey already found (the control GATT isn't discoverable by a service/name scan).
        if !identifiers.isEmpty {
            for p in central.retrievePeripherals(withIdentifiers: identifiers) {
                if let r = try await attempt(p, work) { return r }
            }
        }
        // 3) Last resort: the buds are connected as classic audio, so scan for the advertiser and connect.
        if let p = await scan(seconds: 12), let r = try await attempt(p, work) {
            return r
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

    /// Connects to `p`, and if it offers the BES control service, runs `work` on it. Returns nil (no throw) when
    /// the peripheral can't be connected or doesn't have the service, so the caller can try the next candidate.
    private func attempt<T: Sendable>(_ p: CBPeripheral,
                                      _ work: @MainActor () async throws(ProbeError) -> T) async throws(ProbeError) -> T? {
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
            guard await wait(seconds: 10, { central.connect(p) }), p.state == .connected else { return nil }
        }
        guard await wait(seconds: 10, { p.discoverServices([Self.service]) }),
              let service = p.services?.first(where: { $0.uuid == Self.service }) else { return nil }
        guard await wait(seconds: 10, { p.discoverCharacteristics([Self.txUUID, Self.rxUUID], for: service) }) else {
            return nil
        }
        let chars = service.characteristics ?? []
        tx = chars.first { $0.uuid == Self.txUUID }
        rx = chars.first { $0.uuid == Self.rxUUID }
        guard tx != nil, let rx else { return nil }

        _ = await wait(seconds: 5) { p.setNotifyValue(true, for: rx) }

        return try await work()
    }

    /// Sends one getter and returns the raw reply.
    private func ask(_ read: BES.Read) async throws(ProbeError) -> [UInt8]? {
        let frame = read.frame
        // Belt and braces: only getters this class produces, but the guard decides, never the caller.
        guard BES.Guard.check(frame) else { throw .blocked }
        return await exchange(frame)
    }

    /// Puts a frame on the wire and collects the reply. Callers check the guard first.
    private func exchange(_ frame: [UInt8]) async -> [UInt8]? {
        guard let p = current, let tx, p.state == .connected else { return nil }
        let type: CBCharacteristicWriteType = tx.properties.contains(.write) ? .withResponse : .withoutResponse
        replyBuffer = []
        writeAccepted = nil
        _ = await wait(seconds: 3) { p.writeValue(Data(frame), for: tx, type: type) }
        return replyBuffer.isEmpty ? nil : replyBuffer
    }

    // MARK: Write-back test

    /// What the write-back test saw. Replies are raw.
    public struct WriteBack: Sendable {
        public enum Outcome: Sendable, Equatable {
            case notSent        // the EQ could not be read twice the same: nothing was written
            case refused        // Bluetooth refused the write, and the EQ is as before
            case unchanged      // written, and it reads back identically
            case changed        // written, but something else reads back
            case noReadBack     // written, but the EQ could not be read afterwards
        }

        public let deviceName: String?
        public let outcome: Outcome
        public let before: [UInt8]?
        public let sent: [UInt8]?
        /// Whether the Bluetooth write was acknowledged (nil = no word).
        public let accepted: Bool?
        public let answer: [UInt8]?
        public let after: [UInt8]?
    }

    /// Approved 2026-12-27 for this test alone: reads the custom EQ twice, hands it to `backUp`, writes exactly the
    /// same bytes back once and reads again. Never retries the write and never sends any other value.
    public func writeBackEQ(name: String? = nil, identifiers: [UUID] = [],
                            backUp: @MainActor ([UInt8]) -> Bool) async throws(ProbeError) -> WriteBack {
        try await reach(name: name, identifiers: identifiers) { () async throws(ProbeError) -> WriteBack in
            let device = self.current?.name
            let first = try await self.ask(.customEq)
            let second = try await self.ask(.customEq)
            guard let before = first, before == second, let frame = BES.writeBackFrame(of: before), backUp(before) else {
                return WriteBack(deviceName: device, outcome: .notSent, before: first, sent: nil, accepted: nil,
                                 answer: nil, after: second)
            }
            guard BES.Guard.checkWriteBack(frame, of: before) else { throw .blocked }
            let answer = await self.exchange(frame)
            let accepted = self.writeAccepted
            try? await Task.sleep(for: .seconds(1))
            var after = try await self.ask(.customEq)
            if after.flatMap(BES.parseEQ) == nil { after = try await self.ask(.customEq) }
            let outcome: WriteBack.Outcome = after.flatMap(BES.parseEQ) == nil ? .noReadBack
                : after != before ? .changed : accepted == false ? .refused : .unchanged
            return WriteBack(deviceName: device, outcome: outcome, before: before, sent: frame, accepted: accepted,
                             answer: answer, after: after)
        }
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
        guard peripheral === current, characteristic.uuid == Self.txUUID else { return }
        writeAccepted = error == nil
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
