#if os(macOS)
import Foundation
@preconcurrency import IOBluetooth
import RaceKit

/// Classic SPP (0x1101) on the Mac, for the read-only tests of Huilian and HR builds (RaceKit `CloneReads`).
/// Apps on iOS can't open SPP without MFi; the Mac can through IOBluetooth. Every frame passes the family's guard
/// before it is written, and the channel is opened only for one test and closed again right after.
@MainActor
enum ClassicSPP {
    /// A paired classic device that is connected now.
    struct Device: Identifiable, Equatable {
        var id: String { address }
        let address: String
        let name: String
        let offersSPP: Bool
        let offersAirohaSPP: Bool
        let offersAAP: Bool

        /// SPP without the Airoha channel: the Huilian read test may be offered.
        var huilianCandidate: Bool { offersSPP && !offersAirohaSPP }
        var looksLikeHuilian: Bool { huilianCandidate && offersAAP }
        /// Airoha channel plus SPP: where an HR build answers `AT+CB`.
        var hrCandidate: Bool { offersSPP && offersAirohaSPP }

        /// For the report: the SDP services FlyEQ looked for, never the address.
        var uuids: [String] {
            [(offersSPP, Huilian.sppUUID), (offersAirohaSPP, "00000000-0000-0000-0099-aabbccddeeff"),
             (offersAAP, Huilian.aapUUID)].filter(\.0).map(\.1)
        }
    }

    enum SPPError: LocalizedError {
        case notConnected, noSPP, refused, blocked, wrongChannel

        var errorDescription: String? {
            switch self {
            case .notConnected: String(localized: "The earbuds are not connected to this Mac.")
            case .noSPP: String(localized: "The earbuds offer no serial port (SPP).")
            case .refused: String(localized: "The earbuds did not open the serial port.")
            case .blocked: String(localized: "FlyEQ blocked a command that is not approved.")
            case .wrongChannel: String(localized: "macOS opened a different channel than the serial port, so FlyEQ sent nothing.")
            }
        }
    }

    static func uuid(_ bytes: [UInt8]) -> IOBluetoothSDPUUID {
        bytes.withUnsafeBytes { IOBluetoothSDPUUID(bytes: $0.baseAddress, length: bytes.count) }
    }

    static let spp = IOBluetoothSDPUUID(uuid16: 0x1101)
    static let airohaSPP = uuid([0, 0, 0, 0, 0, 0, 0, 0, 0x00, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
    static let aap = uuid([0x74, 0xEC, 0x21, 0x72, 0x0B, 0xAD, 0x4D, 0x01, 0x8F, 0x77, 0x99, 0x7B, 0x2B, 0xE0, 0x72, 0x2A])

    /// Paired devices connected right now, from the system's SDP cache (nothing is sent).
    static func connectedDevices() -> [Device] {
        let all = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return all.filter { $0.isConnected() }.compactMap { d in
            guard let address = d.addressString else { return nil }
            return Device(address: address, name: d.name ?? String(localized: "Bluetooth device"),
                          offersSPP: d.getServiceRecord(for: spp) != nil,
                          offersAirohaSPP: d.getServiceRecord(for: airohaSPP) != nil,
                          offersAAP: d.getServiceRecord(for: aap) != nil)
        }
        .sorted { $0.name < $1.name }
    }

    /// Huilian read test: the four approved reads one after the other, 3 s each. Command → payload (nil = no answer).
    static func huilianReads(_ device: Device) async throws -> [(Huilian.Read, [UInt8]?)] {
        let link = try await Link.open(device)
        defer { link.close() }
        var out: [(Huilian.Read, [UInt8]?)] = []
        for read in Huilian.Read.allCases {
            var reader = Huilian.ReplyReader()
            var payload: [UInt8]?
            try await link.exchange(read.frame, guard: Huilian.Guard.check, timeout: Huilian.timeout) { bytes in
                payload = reader.feed(bytes, cmd: read.rawValue)
                return payload != nil
            }
            out.append((read, payload))
        }
        return out
    }

    /// Bluetrum read test (Pro 3 SE / XiaoBai): the four ASCII queries one after the other. Command → raw reply
    /// (nil = no answer). Each frame passes `Bluetrum.Guard` first; the FOT/OTA magic is never sent.
    static func bluetrumReads(_ device: Device) async throws -> [(Bluetrum.Read, [UInt8]?)] {
        let link = try await Link.open(device)
        defer { link.close() }
        var out: [(Bluetrum.Read, [UInt8]?)] = []
        for read in Bluetrum.Read.allCases {
            var buffer: [UInt8] = []
            try await link.exchange(read.frame, guard: Bluetrum.Guard.check, timeout: Bluetrum.timeout) { bytes in
                buffer += bytes
                return Self.bluetrumComplete(read, buffer)
            }
            out.append((read, buffer.isEmpty ? nil : buffer))
        }
        return out
    }

    /// A Bluetrum reply looks complete once it parses (CRC-checked for EQ/DRC), so the read can stop before the timeout.
    private static func bluetrumComplete(_ read: Bluetrum.Read, _ b: [UInt8]) -> Bool {
        switch read {
        case .eqCaps: Bluetrum.parseEqCaps(b) != nil
        case .drcCaps: Bluetrum.parseDrcCaps(b) != nil
        case .ancMode: Bluetrum.ancPresent(b)
        case .aec: Bluetrum.parseAec(b) != nil
        }
    }

    /// Approved noise-control write (off / ANC / transparency, both channels). Runs the four read queries first, as
    /// Studio's client does (handshake), then sends the one 16-byte ANC frame and reads the `Y` ACK. Returns the ACK
    /// error code (0 = OK), or nil if no valid ACK arrived in time, and the bytes that came in, for the report. Nothing is persisted (RAM/live); there is no
    /// mode read-back, so the caller confirms the change by ear.
    static func bluetrumSetAnc(_ device: Device, _ mode: Bluetrum.AncMode) async throws -> (ack: Int?, raw: [UInt8]) {
        let link = try await Link.open(device)
        defer { link.close() }
        for read in Bluetrum.Read.allCases {
            var buffer: [UInt8] = []
            try? await link.exchange(read.frame, guard: Bluetrum.Guard.check, timeout: Bluetrum.timeout) { bytes in
                buffer += bytes
                return Self.bluetrumComplete(read, buffer)
            }
        }
        var ackBuffer: [UInt8] = []
        var ack: Int?
        try await link.exchange(Bluetrum.ancFrame(mode), guard: Bluetrum.Guard.check, timeout: Bluetrum.timeout) { bytes in
            ackBuffer += bytes
            if let err = Bluetrum.parseAncAck(ackBuffer) { ack = err; return true }
            return false
        }
        return (ack, ackBuffer)
    }

    /// Approved EQ write of the guided test: one of the three fixed `Bluetrum.EQTest` frames. Reads first on the same
    /// connection and sends nothing unless the earbuds just reported `EQ1*`. Same result as `bluetrumSetAnc`.
    static func bluetrumSetEQ(_ device: Device, _ step: Bluetrum.EQTest) async throws -> (ack: Int?, raw: [UInt8]) {
        let link = try await Link.open(device)
        defer { link.close() }
        var caps: Bluetrum.EqCaps?
        for read in Bluetrum.Read.allCases {
            var buffer: [UInt8] = []
            try? await link.exchange(read.frame, guard: Bluetrum.Guard.check, timeout: Bluetrum.timeout) { bytes in
                buffer += bytes
                return Self.bluetrumComplete(read, buffer)
            }
            if read == .eqCaps { caps = Bluetrum.parseEqCaps(buffer) }
        }
        guard Bluetrum.EQTest.supported(caps) else { throw SPPError.blocked }
        var ackBuffer: [UInt8] = []
        var ack: Int?
        try await link.exchange(step.frame, guard: Bluetrum.Guard.check, timeout: Bluetrum.timeout) { bytes in
            ackBuffer += bytes
            if let err = Bluetrum.parseEQAck(ackBuffer) { ack = err; return true }
            return false
        }
        return (ack, ackBuffer)
    }

    /// Approved Huilian noise-control write (wind / ANC / transparency / adaptive). Sends the anti-clone handshake
    /// frame first (blind, no crypto on our side), then `C0 69 01 <code>`, then reads back `C0 59`. Returns the
    /// read-back mode, or nil if no `C0 59` reply came. RAM/live; set codes differ from the read mapping.
    static func huilianSetNoise(_ device: Device, _ mode: Huilian.NoiseSet) async throws -> CloneNoiseMode? {
        let link = try await Link.open(device)
        defer { link.close() }
        try? await link.exchange(Huilian.handshakeFrame(), guard: Huilian.Guard.check,
                                 timeout: .milliseconds(600)) { _ in false }
        try await link.exchange(mode.frame, guard: Huilian.Guard.check, timeout: .milliseconds(600)) { _ in false }
        var reader = Huilian.ReplyReader()
        var payload: [UInt8]?
        try? await link.exchange(Huilian.Read.noiseMode.frame, guard: Huilian.Guard.check,
                                 timeout: Huilian.timeout) { bytes in
            if let p = reader.feed(bytes, cmd: Huilian.Read.noiseMode.rawValue) { payload = p; return true }
            return false
        }
        return payload.flatMap(Huilian.noiseMode)
    }

    /// Approved HR noise-control write (`AT+CE=<code>`). Sends the set, then reads back `AT+CE` → `CE=<code>`.
    /// Returns the read-back code (0 ANC, 1 off, 2 transparency, 3 adaptive), or nil if no CE answer came.
    static func hrSetNoise(_ device: Device, _ mode: HRBuild.NoiseSet) async throws -> Int? {
        let link = try await Link.open(device)
        defer { link.close() }
        try await link.exchange(mode.frame, guard: HRBuild.Guard.check, timeout: HRBuild.timeout) { bytes in
            let t = String(decoding: bytes, as: UTF8.self)
            return t.contains("CE=") || t.contains("OK")
        }
        var text = ""
        try? await link.exchange(HRBuild.readNoise, guard: HRBuild.Guard.check, timeout: HRBuild.timeout) { bytes in
            text += String(decoding: bytes, as: UTF8.self)
            return text.contains("CE=")
        }
        return HRBuild.parse(text)["CE"].flatMap { Int($0) }
    }

    /// HR check: exactly `AT+CB`, then the answer lines for up to 3 s. Serial numbers are dropped by the parser.
    static func hrStatus(_ device: Device) async throws -> HRBuild.Status {
        let link = try await Link.open(device)
        defer { link.close() }
        var text = ""
        try await link.exchange(HRBuild.readStatus, guard: HRBuild.Guard.check, timeout: HRBuild.timeout) { bytes in
            text += String(decoding: bytes, as: UTF8.self)
            // BullSuper's burst ends with the status lines; stop early once `CB=` and an `OK` are in.
            return text.contains("CB=") && text.contains("OK")
        }
        return HRBuild.Status(HRBuild.parse(text))
    }

    /// One RFCOMM channel to the device's SPP service.
    @MainActor
    final class Link: NSObject, IOBluetoothRFCOMMChannelDelegate {
        private let device: IOBluetoothDevice
        private var channel: IOBluetoothRFCOMMChannel?
        private var openCont: CheckedContinuation<Void, Error>?
        private var openSeq = 0
        /// The channel asked for; the one that opens must match it before anything is sent.
        private var requested: BluetoothRFCOMMChannelID = 0
        private var onData: (([UInt8]) -> Void)?

        private init(device: IOBluetoothDevice) {
            self.device = device
        }

        static func open(_ d: Device) async throws -> Link {
            guard let device = IOBluetoothDevice(addressString: d.address), device.isConnected() else {
                throw SPPError.notConnected
            }
            // The channel from the record itself (`SDPChannel`): macOS can report Handsfree instead.
            guard let record = device.getServiceRecord(for: ClassicSPP.spp), let ch = SDPChannel.rfcomm(record) else {
                throw SPPError.noSPP
            }
            let link = Link(device: device)
            // macOS 26 routes IOBluetooth through a CoreBluetooth shim; an RFCOMM open right away is sometimes
            // dropped. One retry after a second covers it.
            do {
                try await link.openChannel(ch)
            } catch {
                try await Task.sleep(for: .seconds(1))
                try await link.openChannel(ch)
            }
            return link
        }

        private func openChannel(_ id: BluetoothRFCOMMChannelID) async throws {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                openCont = c
                requested = id
                var ch: IOBluetoothRFCOMMChannel?
                let status = device.openRFCOMMChannelAsync(&ch, withChannelID: id, delegate: self)
                channel = ch
                guard status == kIOReturnSuccess else { return finishOpen(SPPError.refused) }
                openSeq += 1
                let seq = openSeq
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(6))
                    guard let self, self.openSeq == seq else { return }
                    self.finishOpen(SPPError.refused)
                }
            }
        }

        private func finishOpen(_ error: Error?) {
            guard let c = openCont else { return }
            openCont = nil
            if let error {
                channel?.close()
                channel = nil
                c.resume(throwing: error)
            } else {
                c.resume()
            }
        }

        /// Writes `frame` if `guard` lets it through, then feeds incoming bytes to `done` until it returns true or the
        /// time is up. No answer is a result, not an error.
        func exchange(_ frame: [UInt8], guard check: ([UInt8]) -> Bool, timeout: Duration,
                      done: @escaping ([UInt8]) -> Bool) async throws {
            guard check(frame) else { throw SPPError.blocked }
            guard let channel, channel.isOpen() else { throw SPPError.notConnected }
            var finished = false
            onData = { bytes in if !finished, done(bytes) { finished = true } }
            defer { onData = nil }
            var bytes = frame
            let status = bytes.withUnsafeMutableBytes { channel.writeSync($0.baseAddress, length: UInt16($0.count)) }
            guard status == kIOReturnSuccess else { throw SPPError.refused }
            let deadline = ContinuousClock.now + timeout
            while !finished, ContinuousClock.now < deadline, channel.isOpen() {
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        func close() {
            channel?.setDelegate(nil)
            channel?.close()
            channel = nil
        }

        nonisolated func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!,
                                           length dataLength: Int) {
            guard let dataPointer, dataLength > 0 else { return }
            let bytes = [UInt8](UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
            MainActor.assumeIsolated { onData?(bytes) }
        }

        nonisolated func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
            let opened = rfcommChannel?.getID()
            MainActor.assumeIsolated {
                guard error == kIOReturnSuccess else { return finishOpen(SPPError.refused) }
                finishOpen(opened == requested ? nil : SPPError.wrongChannel)
            }
        }

        nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
            MainActor.assumeIsolated { finishOpen(SPPError.refused) }
        }
    }
}
#endif
