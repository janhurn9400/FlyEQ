import Foundation

/// Bluetrum earbuds (BT892x/BT893x), e.g. the "Pro 3 SE" / XiaoBai (issue #11): read-only support over classic SPP.
/// Not Airoha, Huilian or Jieli, and no companion app — the control channel is the Bluetrum debug/OTA SPP endpoint.
/// Everything here is ported from **AirReps Studio** (MIT, `src/lib/bluetrum.ts`, `docs/bluetrum-pro3-se.md`,
/// hardware-verified there on a real Pro 3 SE), **never tested by us on real hardware**. Only facts taken over.
///
/// Transport: classic Bluetooth, **SPP/RFCOMM channel 1** (`0x1101`, MTU 256). iOS cannot do SPP and these buds expose
/// no GATT control service, so the read test runs on **Mac and Android only** (like Huilian/HR), never iPhone.
///
/// Only ASCII read queries are ever sent (`EQ?#`, `DR?#`, `ANC?`, `aec?`), each through [Guard]. The writes
/// (`EQ0#`, `ANC`, `aec`) and especially the **FOT/OTA auth magic** are deliberately absent (CLAUDE.md hard rules).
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

    /// Read-only allowlist: exactly the four ASCII query frames, nothing else.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool { Read.allCases.contains { $0.frame == frame } }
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

    /// Parse a 12-byte `EQ?#` reply `['E','Q','0'|'1','*', sizeLo, sizeHi, maxBands, _, _, flags, crcLo, crcHi]`.
    public static func parseEqCaps(_ f: [UInt8]) -> EqCaps? {
        guard f.count >= 12, f[0] == 0x45, f[1] == 0x51, f[2] == 0x30 || f[2] == 0x31, f[3] == 0x2A else { return nil }
        let frame = Array(f.prefix(12))
        guard verifyCrc16(frame), (Int(frame[4]) | (Int(frame[5]) << 8)) == 6 else { return nil }
        return EqCaps(protocolVersion: frame[2] == 0x31 ? 1 : 0,
                      maxBands: frame[6] == 0 ? 10 : Int(frame[6]),
                      ancEqSupported: frame[9] & 0x01 != 0)
    }

    /// Parse a 12-byte `DR?#` reply `['D','R', ver, '*', sizeLo, sizeHi, bands, _, _, flags, crcLo, crcHi]`.
    public static func parseDrcCaps(_ f: [UInt8]) -> DrcCaps? {
        guard f.count >= 12, f[0] == 0x44, f[1] == 0x52, f[3] == 0x2A else { return nil }
        let frame = Array(f.prefix(12))
        guard verifyCrc16(frame) else { return nil }
        return DrcCaps(protocolVersion: max(0, Int(frame[2]) - 0x30), bands: Int(frame[6]))
    }

    /// `ANC?` answers `"ANC*"` (`41 4E 43 2A`) when the noise-control subsystem is present (no mode read-back opcode).
    public static func ancPresent(_ f: [UInt8]) -> Bool {
        f.count >= 4 && f[0] == 0x41 && f[1] == 0x4E && f[2] == 0x43 && f[3] == 0x2A
    }

    /// Parse an 11-byte `aec?` reply `['a','e','c', anlGain, digGain, postGain, noiseLo, noiseHi, echo, far, 0]`.
    public static func parseAec(_ f: [UInt8]) -> Aec? {
        guard f.count >= 11, f[0] == 0x61, f[1] == 0x65, f[2] == 0x63 else { return nil }
        return Aec(micAnalogGain: Int(f[3]), micDigitalGain: Int(f[4]), micPostGain: Int(f[5]) & 0x0F,
                   noiseThreshold: Int(f[6]) | (Int(f[7]) << 8), echoLevel: Int(f[8]), farOffset: Int(f[9]))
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
