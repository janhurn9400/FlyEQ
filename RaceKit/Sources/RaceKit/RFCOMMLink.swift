#if os(macOS)
import Foundation
@preconcurrency import IOBluetooth

/// RACE over classic Bluetooth RFCOMM (Airoha SPP `00000000-0000-0000-0099-AABBCCDDEEFF`) on the Mac, the way
/// Flycc Android talks to the buds. Framing and IDs are the same as over GATT; every frame passes `OutgoingGuard`.
///
/// Only devices whose SDP record lists the Airoha SPP service are used, on the channel that record names: no
/// guessed channels, so RACE bytes never land on HFP or another service. Ported from the AirReps Studio port
/// (phase 1), which is what Studio needs its Python "macOS bridge" for.
@MainActor
public final class RFCOMMLink: NSObject, RaceTransport {
    /// A paired classic device that is connected now and offers the Airoha SPP service.
    public struct Candidate: Equatable, Sendable {
        public let address: String
        public let name: String
    }

    static let raceUUID: IOBluetoothSDPUUID = {
        let bytes: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0, 0x00, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
        return bytes.withUnsafeBytes { IOBluetoothSDPUUID(bytes: $0.baseAddress, length: 16) }
    }()

    public var onReady: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onDisconnect: (() -> Void)?
    public private(set) var isReady = false
    public let name: String
    /// The Bluetooth address, for the app's device profiles.
    public var deviceID: String? { device.addressString.map { "bt:" + $0.lowercased() } }

    private let device: IOBluetoothDevice
    private var channel: IOBluetoothRFCOMMChannel?
    private var channelID: BluetoothRFCOMMChannelID = 0
    private var openCont: CheckedContinuation<Void, Error>?
    private var openSeq = 0
    private var closing = false
    private var framesWritten = 0
    private var lastWriteError: String?

    public enum LinkError: Error { case noDevice, noService, refused, wrongChannel }

    /// Connected devices with the Airoha SPP service in the system's SDP cache. Sends nothing.
    public static func candidates() -> [Candidate] {
        let all = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return all.compactMap { d in
            guard d.isConnected(), d.getServiceRecord(for: raceUUID) != nil, let address = d.addressString else { return nil }
            return Candidate(address: address, name: d.name ?? "Earbuds")
        }
    }

    private init(device: IOBluetoothDevice) {
        self.device = device
        name = device.name ?? "Earbuds"
        super.init()
    }

    /// Opens the RACE channel of a candidate. Throws when the device has no Airoha SPP record or refuses.
    public static func open(_ candidate: Candidate) async throws -> RFCOMMLink {
        guard let device = IOBluetoothDevice(addressString: candidate.address), device.isConnected() else {
            throw LinkError.noDevice
        }
        // The channel from the record itself (`SDPChannel`): macOS can report Handsfree instead.
        guard let record = device.getServiceRecord(for: raceUUID), let ch = SDPChannel.rfcomm(record) else {
            throw LinkError.noService
        }
        let link = RFCOMMLink(device: device)
        link.channelID = ch
        // macOS 26 routes IOBluetooth through a CoreBluetooth shim that comes up asynchronously; an open issued
        // right away is sometimes dropped. Retry a few times within ~10 s.
        var lastError: Error = LinkError.refused
        for attempt in 0..<4 {
            if attempt > 0 { try await Task.sleep(for: .seconds(1.5)) }
            do {
                try await link.openChannel()
                link.isReady = true
                return link
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func openChannel() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            openCont = c
            var ch: IOBluetoothRFCOMMChannel?
            let status = device.openRFCOMMChannelAsync(&ch, withChannelID: channelID, delegate: self)
            channel = ch
            guard status == kIOReturnSuccess else { return finishOpen(LinkError.refused) }
            openSeq += 1
            let seq = openSeq
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self, self.openSeq == seq else { return }
                self.finishOpen(LinkError.refused)
            }
        }
    }

    private func finishOpen(_ error: Error?) {
        guard let c = openCont else { return }
        openCont = nil
        openSeq += 1
        if let error {
            channel?.setDelegate(nil)
            channel?.close()
            channel = nil
            c.resume(throwing: error)
        } else {
            c.resume()
        }
    }

    public func write(_ frame: [UInt8]) throws(TransportError) {
        let verdict = OutgoingGuard.check(frame)
        guard verdict.allowed else { throw .blocked(verdict.reason) }
        guard isReady, let channel, channel.isOpen() else { throw .notReady }
        // RFCOMM carries a byte stream: pieces of at most the channel MTU, the buds reassemble the frame by its length.
        let mtu = max(16, Int(channel.getMTU()))
        var at = 0
        while at < frame.count {
            var piece = Array(frame[at..<min(at + mtu, frame.count)])
            let status = piece.withUnsafeMutableBytes { channel.writeSync($0.baseAddress, length: UInt16($0.count)) }
            guard status == kIOReturnSuccess else {
                lastWriteError = String(format: "IOReturn 0x%08x", status)
                throw .notReady
            }
            at += piece.count
        }
        framesWritten += 1
    }

    public var linkInfo: String? {
        var parts = ["RFCOMM channel \(channelID)", "MTU \(channel.map { Int($0.getMTU()) } ?? 0)", "frames \(framesWritten)"]
        if let lastWriteError { parts.append("last write error: \(lastWriteError)") }
        return parts.joined(separator: ", ")
    }

    public func close() {
        closing = true
        isReady = false
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
    }

    private func closed() {
        finishOpen(LinkError.refused)
        guard isReady else { return }
        isReady = false
        channel = nil
        if !closing { onDisconnect?() }
    }
}

extension RFCOMMLink: IOBluetoothRFCOMMChannelDelegate {
    nonisolated public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                                              data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard let dataPointer, dataLength > 0 else { return }
        let bytes = [UInt8](UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        MainActor.assumeIsolated { onData?(bytes) }
    }

    nonisolated public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        let opened = rfcommChannel?.getID()
        MainActor.assumeIsolated {
            guard error == kIOReturnSuccess else { return finishOpen(LinkError.refused) }
            // Nothing is sent unless the channel that opened is the one the record names.
            finishOpen(opened == channelID ? nil : LinkError.wrongChannel)
        }
    }

    nonisolated public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        MainActor.assumeIsolated { closed() }
    }
}
#endif
