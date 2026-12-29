import Foundation

/// Bluetrum earbuds (BT892x/BT893x), e.g. the "Pro 3 SE" / XiaoBai (issue #11): read-only support over classic SPP.
/// Not Airoha, Huilian or Jieli, and no companion app — the control channel is the Bluetrum debug/OTA SPP endpoint.
/// Everything here is ported from **AirReps Studio** (MIT, `src/lib/bluetrum.ts`, `docs/bluetrum-pro3-se.md`,
/// hardware-verified there on a real Pro 3 SE). The four **reads** are now also confirmed on our side (2026-12-21)
/// against a real Bluetrum pair: it surfaced in the issue #13 report under the generic classic name "AirPods Pro"
/// (most likely the Pro 3 SE of #14/#11) and answered `EQ?#`/`ANC?`/`DR?#`/`aec?` with CRC-valid frames; the BES2600
/// ("CsPro2") in that same report answered nothing and is a different chip. The **ANC write** is confirmed by ear on a
/// real Pro 3 SE (2026-12-29, tester report); the other writes are unverified.
///
/// Transport: classic Bluetooth, **SPP/RFCOMM channel 1** (`0x1101`, MTU 256). iOS cannot do SPP and these buds expose
/// no GATT control service, so the read test runs on **Mac and Android only** (like Huilian/HR), never iPhone.
///
/// Only the ASCII read queries (`EQ?#`, `DR?#`, `ANC?`, `aec?`) the three approved ANC frames and the three EQ frames
/// of the guided test ([EQTest]) are ever sent, each through [Guard]. Any other `EQ0#`, the `aec` write and especially the **FOT/OTA auth magic** are deliberately absent (CLAUDE.md hard rules).
public enum Bluetrum {
    /// Serial Port Profile: the Bluetrum debug/OTA endpoint (RFCOMM channel 1, MTU 256).
    public static let sppUUID = "00001101-0000-1000-8000-00805f9b34fb"
    /// The BLE Find My service these buds spoof; used only to recognise them, never for control.
    public static let findMyService = "4715650b-5e9d-4ac2-b898-a4fc0aa5df78"
    public static let timeout: Duration = .seconds(2)

    /// The FOT/OTA unlock magic. **Never sent.** Once seen, the firmware latches into OTA mode and swallows every
    /// later SPP frame until the link drops (docs/protocol.md → "Bluetrum earbuds"). Kept here only to be explicit.
    public static let fotAuthMagic: [UInt8] = [0xCC, 0xAA, 0x55, 0xEE, 0x12, 0x19, 0xE4]

    /// The only commands ever sent: four ASCII read queries. `EQ?#` is the handshake and must answer with a valid CRC.
    public enum Read: CaseIterable, Sendable {
        case eqCaps, ancMode, drcCaps, aec

        public var frame: [UInt8] {
            switch self {
            case .eqCaps: Array("EQ?#".utf8)
            case .ancMode: Array("ANC?".utf8)
            case .drcCaps: Array("DR?#".utf8)
            case .aec: Array("aec?".utf8)
            }
        }

        public var label: String {
            switch self {
            case .eqCaps: "EQ"
            case .ancMode: "Noise control"
            case .drcCaps: "Dynamic range (DRC)"
            case .aec: "Call mic / AEC"
            }
        }
    }

    /// Noise-control modes we can set. Approved write (2026-12-21); see docs/protocol.md → Approved write commands.
    /// Bluetrum exposes no mode read-back opcode, so the effect is confirmed by ear, not by reading it back.
    public enum AncMode: String, CaseIterable, Sendable {
        case off, anc, transparency

        /// The `bit_ctl` byte (byte 6) of the ANC frame. Bit 1 (save) stays 0, so the write is RAM/live only.
        var ctl: UInt8 {
            switch self {
            case .off: 0x00
            case .anc: 0x01
            case .transparency: 0x21
            }
        }

        public var label: String {
            switch self {
            case .off: "Off"
            case .anc: "Noise Cancellation"
            case .transparency: "Transparency"
            }
        }
    }

    /// Build the 16-byte `ANC` write frame: both channels (3), no FF/FB gain trim (0), trailing CRC-16 LE.
    /// Only these three frames are ever built, and `Guard` allows only these three (plus the four reads).
    public static func ancFrame(_ mode: AncMode) -> [UInt8] {
        var f: [UInt8] = [0x41, 0x4E, 0x43, 0x00, 0x0B, 0x03, mode.ctl, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        let crc = crc16(f[0..<f.count])
        f.append(UInt8(crc & 0xFF))
        f.append(UInt8(crc >> 8))
        return f
    }

    /// The three approved ANC frames, for the allowlist.
    static let approvedAncFrames: [[UInt8]] = AncMode.allCases.map(ancFrame)

    /// ACK to an ANC write: 4 bytes `59 00 <err> <chk>` ('Y'), `chk = -(0x59 + err) & 0xFF`. Returns the error
    /// code (0 = OK, 1 = CRC, 2 = bad channel), or nil if no valid ANC ACK is in the bytes. Scans like the read
    /// parsers do: the earbuds stream log lines all the time, so the ACK can sit behind them. The log is plain
    /// text and has no zero byte, so it can't be mistaken for an ACK.
    public static func parseAncAck(_ f: [UInt8]) -> Int? {
        scanFrame(f, len: 4) { w in
            let err = Int(w[2])
            guard w[0] == 0x59, w[1] == 0x00, w[3] == UInt8(truncatingIfNeeded: -(0x59 + err)) else { return nil }
            return err
        }
    }

    /// The EQ settings of the guided Mac test. Approved write (2026-12-29), these three frames only; see
    /// docs/protocol.md → Approved write commands. Confirmed on a real Pro 3 SE the same day (audible,
    /// ACK 0). The earbuds can't report the curve that plays, so there is no backup, and ten seconds in the closed
    /// case did not bring the original sound back; whether anything does is open.
    public enum EQTest: String, CaseIterable, Sendable {
        case moreBass, lessBass, neutral

        /// One low shelf. Both bass steps carry the same overall gain, so between them only the bass changes and the
        /// boost can't clip; "neutral" is a flat band at full level.
        public var frame: [UInt8] {
            let gain: Double = switch self {
            case .moreBass: 6
            case .lessBass: -6
            case .neutral: 0
            }
            return buildEQFrame([EQBand(freq: 150, gain: gain, q: 0.71, type: .lowshelf)],
                                preGainDb: self == .neutral ? 0 : -6)
        }

        /// The frames are built for `EQ1*` firmware (Q27). Anything else would read the numbers 16 times too large.
        public static func supported(_ caps: EqCaps?) -> Bool {
            guard let caps else { return false }
            return caps.protocolVersion == 1 && caps.maxBands >= 1
        }
    }

    static let approvedEQFrames: [[UInt8]] = EQTest.allCases.map(\.frame)

    /// ACK to an EQ write: 4 bytes `41 <band_num> <err> <chk>` ('A'), `chk = -(0x41 + band_num + err) & 0xFF`; we
    /// always send band_num 0. Returns the error code (0 = OK, 1 = CRC), or nil if no valid ACK is in the bytes.
    public static func parseEQAck(_ f: [UInt8]) -> Int? {
        scanFrame(f, len: 4) { w in
            let err = Int(w[2])
            guard w[0] == 0x41, w[1] == 0x00, w[3] == UInt8(truncatingIfNeeded: -(0x41 + err)) else { return nil }
            return err
        }
    }

    /// Allowlist: the four ASCII read queries, the three approved ANC frames and the three frames of the guided EQ
    /// test, nothing else. The FOT/OTA magic, the aec write, any other EQ and any other ANC frame are rejected.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool {
            Read.allCases.contains { $0.frame == frame } || approvedAncFrames.contains(frame)
                || approvedEQFrames.contains(frame)
        }
    }

    /// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, non-reflected), serialised little-endian on the wire.
    public static func crc16(_ bytes: ArraySlice<UInt8>, seed: UInt16 = 0xFFFF) -> UInt16 {
        var crc = seed
        for b in bytes {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : (crc << 1)
            }
        }
        return crc
    }

    /// True when a reply's trailing little-endian CRC-16 matches its body.
    public static func verifyCrc16(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 3 else { return false }
        let expected = crc16(frame[0..<(frame.count - 2)])
        let got = UInt16(frame[frame.count - 2]) | (UInt16(frame[frame.count - 1]) << 8)
        return expected == got
    }

    public struct EqCaps: Sendable, Equatable { public let protocolVersion: Int; public let maxBands: Int; public let ancEqSupported: Bool }
    public struct DrcCaps: Sendable, Equatable { public let protocolVersion: Int; public let bands: Int }
    public struct Aec: Sendable, Equatable {
        public let micAnalogGain: Int, micDigitalGain: Int, micPostGain: Int
        public let noiseThreshold: Int, echoLevel: Int, farOffset: Int
    }

    /// Scan the reply for the first `len`-byte window the `parse` closure accepts. The Bluetrum SPP debug endpoint on
    /// some units streams a continuous log flood (seen in the issue #13 report, where the real `EQ1*` frame sat at
    /// offset 102 behind CSV telemetry), so the reply can sit at an arbitrary offset, not at the buffer start.
    /// CRC/signature checks inside `parse` reject the surrounding noise. Studio's own RX matcher only looks at offset
    /// 0, so scanning here is strictly more tolerant than the reference.
    static func scanFrame<T>(_ f: [UInt8], len: Int, _ parse: ([UInt8]) -> T?) -> T? {
        guard f.count >= len else { return nil }
        for i in 0...(f.count - len) {
            if let v = parse(Array(f[i..<(i + len)])) { return v }
        }
        return nil
    }

    /// Parse a 12-byte `EQ?#` reply `['E','Q','0'|'1','*', sizeLo, sizeHi, maxBands, _, _, flags, crcLo, crcHi]`.
    /// Hardware-confirmed 2026-12-21 (Bluetrum "AirPods Pro" pair in the #13 report): `45 51 31 2A 06 00 0C 04 05 01 27 DB` → EQ1*, 12 bands, ANC EQ.
    public static func parseEqCaps(_ f: [UInt8]) -> EqCaps? {
        scanFrame(f, len: 12) { frame in
            guard frame[0] == 0x45, frame[1] == 0x51, frame[2] == 0x30 || frame[2] == 0x31, frame[3] == 0x2A,
                  verifyCrc16(frame), (Int(frame[4]) | (Int(frame[5]) << 8)) == 6 else { return nil }
            return EqCaps(protocolVersion: frame[2] == 0x31 ? 1 : 0,
                          maxBands: frame[6] == 0 ? 10 : Int(frame[6]),
                          ancEqSupported: frame[9] & 0x01 != 0)
        }
    }

    /// Parse a 12-byte `DR?#` reply `['D','R', ver, '*', sizeLo, sizeHi, bands, _, _, flags, crcLo, crcHi]`.
    /// Hardware-confirmed 2026-12-21 (same capture): `44 52 30 2A 06 00 04 00 00 01 03 78` → DR0*, 4 bands.
    public static func parseDrcCaps(_ f: [UInt8]) -> DrcCaps? {
        scanFrame(f, len: 12) { frame in
            guard frame[0] == 0x44, frame[1] == 0x52, frame[3] == 0x2A, verifyCrc16(frame) else { return nil }
            return DrcCaps(protocolVersion: max(0, Int(frame[2]) - 0x30), bands: Int(frame[6]))
        }
    }

    /// `ANC?` answers `"ANC*"` (`41 4E 43 2A`) when the noise-control subsystem is present (no mode read-back opcode).
    public static func ancPresent(_ f: [UInt8]) -> Bool {
        scanFrame(f, len: 4) { w -> Bool? in
            (w[0] == 0x41 && w[1] == 0x4E && w[2] == 0x43 && w[3] == 0x2A) ? true : nil
        } ?? false
    }

    /// Parse an 11-byte `aec?` reply `['a','e','c', anlGain, digGain, postGain, noiseLo, noiseHi, echo, far, 0]`.
    /// No CRC in this frame, so reject a window whose 4th byte is `'?'` — that is our own `aec?` query echoed back,
    /// never a real reply (hardware shows a gain byte there, e.g. `08`).
    public static func parseAec(_ f: [UInt8]) -> Aec? {
        scanFrame(f, len: 11) { w in
            guard w[0] == 0x61, w[1] == 0x65, w[2] == 0x63, w[3] != 0x3F else { return nil }
            return Aec(micAnalogGain: Int(w[3]), micDigitalGain: Int(w[4]), micPostGain: Int(w[5]) & 0x0F,
                       noiseThreshold: Int(w[6]) | (Int(w[7]) << 8), echoLevel: Int(w[8]), farOffset: Int(w[9]))
        }
    }

    /// A readable one-line summary of a reply, or nil to fall back to the raw hex.
    public static func describe(_ read: Read, _ bytes: [UInt8]) -> String? {
        switch read {
        case .eqCaps:
            guard let c = parseEqCaps(bytes) else { return nil }
            return "\(c.maxBands) bands" + (c.ancEqSupported ? " · ANC EQ" : "")
        case .ancMode:
            return ancPresent(bytes) ? "supported" : nil
        case .drcCaps:
            guard let c = parseDrcCaps(bytes) else { return nil }
            return "\(c.bands) bands"
        case .aec:
            guard let a = parseAec(bytes) else { return nil }
            return "mic gain \(a.micAnalogGain)/\(a.micDigitalGain)/\(a.micPostGain)"
        }
    }

    /// SPP present and no Airoha channel: the read test may be offered (same check as Huilian; the GATT Find My service
    /// tells the two apart where the survey sees it).
    public static func canProbe(uuids: [String]) -> Bool {
        let set = Set(uuids.map(UnknownDevice.normalizedUUID))
        return set.contains(UnknownDevice.normalizedUUID(sppUUID)) && set.isDisjoint(with: UnknownDevice.raceUUIDs)
    }
}
