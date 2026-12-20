@preconcurrency import CoreBluetooth
import Foundation

/// Best-effort read-only probe for Huilian earbuds (StarFun app) over **BLE GATT**, for iPhone.
///
/// On the Mac and Android the Huilian read test runs over classic SPP (`ClassicSPP`), which iOS cannot do without MFi.
/// StarFun for iOS very probably reaches the buds over a GATT service instead, with the same `C0` frames, but which
/// characteristic carries them is **not documented or confirmed** (docs/protocol.md → "Huilian earbuds"). So this
/// probe discovers a writable + notify characteristic under the StarFun service (or the generic `FFF0` next to it) and
/// writes the same four approved getters there. It sends **only** `C0 03/05/09/59`, each one checked against
/// `Huilian.Guard` first, and writes nothing else. If these buds don't speak `C0` over GATT, the reads simply get no
/// answer — that outcome is itself useful data for the report. Not yet verified on real Huilian hardware.
@MainActor
public final class HuilianReadProbe: NSObject {
    public enum ProbeError: Error, Sendable, Equatable {
        case bluetoothOff, unauthorized, bluetoothUnavailable
        case notFound        // no connected peripheral offers a usable Huilian/FFF0 GATT channel
        case blocked         // a frame failed the guard (should never happen: only getters are sent)
    }

    /// One command and the reply payload the buds answered with (nil = no answer within the timeout).
    public struct Answer: Sendable {
        public let read: Huilian.Read
        public let payload: [UInt8]?
    }

    public struct Result: Sendable {
        public let deviceName: String?
        public let answers: [Answer]
        public var gotAnyAnswer: Bool { answers.contains { $0.payload != nil } }
    }

    private var central: CBCentralManager?
    private var current: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?

    private var reader = Huilian.ReplyReader()
    private var currentCmd: UInt8 = 0
    private var currentPayload: [UInt8]?

    private var waiter: CheckedContinuation<Bool, Never>?
    private var waiterID = 0

    override public init() { super.init() }

    /// The StarFun service, then the generic `FFF0` next to it: the two places the `C0` channel is likely to live.
    private static let starFun = CBUUID(string: UnknownDevice.starFunService)
    private static let fff0 = CBUUID(string: "FFF0")
    private static let candidates = [starFun, fff0]

    /// Finds a connected peripheral that offers one of the candidate services and runs the getter reads on it.
    public func read(_ reads: [Huilian.Read] = Huilian.Read.allCases) async throws(ProbeError) -> Result {
        let central = try await poweredCentral()
        let peripherals = central.retrieveConnectedPeripherals(withServices: Self.candidates)
        guard let p = peripherals.first else { throw .notFound }
        return try await run(p, reads: reads)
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

    private func run(_ p: CBPeripheral, reads: [Huilian.Read]) async throws(ProbeError) -> Result {
        guard let central else { throw .bluetoothUnavailable }
        p.delegate = self
        current = p
        writeChar = nil; notifyChar = nil
        defer {
            if let notifyChar { p.setNotifyValue(false, for: notifyChar) }
            current = nil
            central.cancelPeripheralConnection(p)
        }

        if p.state != .connected {
            guard await wait(seconds: 10, { central.connect(p) }), p.state == .connected else { throw .notFound }
        }
        guard await wait(seconds: 10, { p.discoverServices(Self.candidates) }) else { throw .notFound }
        // Prefer the StarFun service; fall back to the generic FFF0.
        let services = p.services ?? []
        guard let service = Self.candidates.compactMap({ uuid in services.first { $0.uuid == uuid } }).first else {
            throw .notFound
        }
        guard await wait(seconds: 10, { p.discoverCharacteristics(nil, for: service) }) else { throw .notFound }
        let chars = service.characteristics ?? []
        writeChar = chars.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
        notifyChar = chars.first { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
        guard let writeChar, let notifyChar else { throw .notFound }

        _ = await wait(seconds: 5) { p.setNotifyValue(true, for: notifyChar) }

        let writeType: CBCharacteristicWriteType =
            writeChar.properties.contains(.write) ? .withResponse : .withoutResponse

        var answers: [Answer] = []
        for read in reads {
            let frame = read.frame
            // Belt and braces: only getters this class produces, but the guard decides, never the loop.
            guard Huilian.Guard.check(frame) else { throw .blocked }
            reader = Huilian.ReplyReader()
            currentCmd = read.rawValue
            currentPayload = nil
            _ = await wait(seconds: 3) { p.writeValue(Data(frame), for: writeChar, type: writeType) }
            answers.append(Answer(read: read, payload: currentPayload))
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

extension HuilianReadProbe: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard current == nil else { return }
        if central.state != .unknown, central.state != .resetting { finish(central.state == .poweredOn) }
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

extension HuilianReadProbe: @preconcurrency CBPeripheralDelegate {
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
        guard peripheral === current, characteristic.uuid == notifyChar?.uuid else { return }
        finish(error == nil)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // The reply comes on the notify characteristic, not here; nothing to finish on a write ack.
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === current, characteristic.uuid == notifyChar?.uuid,
              let value = characteristic.value, error == nil else { return }
        if let payload = reader.feed([UInt8](value), cmd: currentCmd) {
            currentPayload = payload
            finish(true)
        }
    }
}
