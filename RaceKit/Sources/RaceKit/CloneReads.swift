// Read-only support for two clone families without Flycc's RACE settings channel: Huilian (StarFun app, `C0`
// frames) and HR builds (BullSuper app, AT text). Both talk over classic SPP (0x1101), which apps can only open on
// the Mac and on Android; on iOS there is no SPP without MFi. Only the reads the maintainer approved are ever built
// (docs/protocol.md → "Huilian earbuds", "HR builds"); each has its own guard, like `OutgoingGuard` for RACE.
//
// Battery and HR decoding follow AirReps Studio (MIT, src/lib/huilian.ts and hr.ts), which cites the vendor apps:
// Huilian battery is [right, left, case] with bit 7 = charging, HR `CE` 0 = ANC, 1 = off. Never checked by us on
// real Huilian or HR buds. Vectors: shared/fixtures/clone-reads.json (android/race tests against the same file).

import Foundation

/// Battery of one side or the case as these clones report it: nil percent = not there or unknown.
public struct CloneBatteryLevel: Equatable, Sendable {
    public var percent: Int?
    public var charging: Bool

    public init(percent: Int?, charging: Bool) {
        self.percent = percent
        self.charging = charging
    }
}

public struct CloneBattery: Equatable, Sendable {
    public var left, right, `case`: CloneBatteryLevel
}

public enum CloneNoiseMode: String, Sendable {
    case off, anc, transparency, adaptive
}

// MARK: - Huilian

public enum Huilian {
    /// Serial Port Profile: Huilian buds publish their command channel (`SL_SPP`, RFCOMM 3) under it.
    public static let sppUUID = "00001101-0000-1000-8000-00805f9b34fb"
    /// Apple Accessory Protocol server, which the Huilian firmware publishes for its AirPods emulation.
    public static let aapUUID = "74ec2172-0bad-4d01-8f77-997b2be0722a"
    /// Per command, as StarFun waits.
    public static let timeout: Duration = .seconds(3)

    public enum Read: UInt8, CaseIterable, Sendable {
        case model = 0x03, firmware = 0x05, battery = 0x09, noiseMode = 0x59

        public var label: String {
            switch self {
            case .model: "Model"
            case .firmware: "Firmware"
            case .battery: "Battery"
            case .noiseMode: "ANC mode"
            }
        }

        public var frame: [UInt8] { [0xC0, rawValue] }
    }

    /// SPP but no Airoha channel among the device's SDP services: the read test may be offered.
    public static func canProbe(uuids: [String]) -> Bool {
        let set = Set(uuids.map(UnknownDevice.normalizedUUID))
        return set.contains(UnknownDevice.normalizedUUID(sppUUID)) && set.isDisjoint(with: UnknownDevice.raceUUIDs)
    }

    /// Plus the AirPods emulation: very likely Huilian.
    public static func looksLikeHuilian(uuids: [String]) -> Bool {
        canProbe(uuids: uuids) && uuids.map(UnknownDevice.normalizedUUID).contains(UnknownDevice.normalizedUUID(aapUUID))
    }

    /// Read-only allowlist for the Huilian channel: exactly `C0 <one of Read>`, no payload.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool {
            frame.count == 2 && frame[0] == 0xC0 && Read(rawValue: frame[1]) != nil
        }
    }

    /// Collects `C0 <cmd> <len> <payload>` replies from a byte stream.
    public struct ReplyReader: Sendable {
        private var buffer: [UInt8] = []
        public init() {}

        /// Adds bytes; returns the payload of the reply to `cmd` once complete, else nil. Other replies are skipped.
        public mutating func feed(_ bytes: [UInt8], cmd: UInt8) -> [UInt8]? {
            buffer += bytes
            while true {
                guard let start = buffer.firstIndex(of: 0xC0) else { buffer.removeAll(); return nil }
                buffer.removeFirst(start)
                guard buffer.count >= 3 else { return nil }
                let len = Int(buffer[2])
                guard buffer.count >= 3 + len else { return nil }
                let frameCmd = buffer[1]
                let payload = Array(buffer[3..<(3 + len)])
                buffer.removeFirst(3 + len)
                if frameCmd == cmd { return payload }
            }
        }
    }

    /// ASCII answers (model, firmware); nil unless printable.
    public static func text(_ payload: [UInt8]) -> String? {
        guard !payload.isEmpty, payload.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return String(decoding: payload, as: UTF8.self)
    }

    /// One battery byte: 0xFF not there, 0x7F unknown, bit 7 charging, else 0…100 %.
    static func level(_ raw: UInt8) -> CloneBatteryLevel {
        switch raw {
        case 0xFF, 0x7F: CloneBatteryLevel(percent: nil, charging: false)
        case 0x80..<0xFF: CloneBatteryLevel(percent: min(100, Int(raw) - 0x80), charging: true)
        case 0...100: CloneBatteryLevel(percent: Int(raw), charging: false)
        default: CloneBatteryLevel(percent: nil, charging: false)
        }
    }

    /// `C0 09`: right, left, case (StarFun `HomeActivity2.setBatteryInfo`, via Studio).
    public static func battery(_ payload: [UInt8]) -> CloneBattery? {
        guard payload.count >= 3 else { return nil }
        return CloneBattery(left: level(payload[1]), right: level(payload[0]), case: level(payload[2]))
    }

    /// `C0 59`: OpenHuilian's index into {0, 1, 2, 5}; Studio reads 3 as adaptive too.
    public static func noiseMode(_ payload: [UInt8]) -> CloneNoiseMode? {
        switch payload.first {
        case 0: .off
        case 1: .anc
        case 2: .transparency
        case 3, 5: .adaptive
        default: nil
        }
    }
}

// MARK: - HR builds

public enum HRBuild {
    public static let sppUUID = Huilian.sppUUID
    /// The only command ever sent: the status read BullSuper sends on every connect.
    public static let readStatus: [UInt8] = Array("AT+CB\r\n".utf8)
    public static let timeout: Duration = .seconds(3)
    /// Chip families HR builds run on (AirReps community table: Airoha 1562AE/E, a few 1563).
    public static let chipFamilies = ["AB1562", "AB1563"]

    /// The chip name FlyEQ read over RACE fits an HR build. TigerBuilder builds on the same chip match too, so only
    /// the `AT+CB` answer decides.
    public static func mightBeHR(chipName: String?) -> Bool {
        guard let chip = chipName?.uppercased() else { return false }
        return chipFamilies.contains { chip.hasPrefix($0) }
    }

    /// Read-only allowlist for the AT channel: exactly `AT+CB\r\n`.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool { frame == readStatus }
    }

    /// `KEY=value` pairs from the answer. Serial numbers (`SN…`) are dropped: they never go into a report.
    public static func parse(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        // `\r\n` is one Character in Swift, so split on newline scalars, not characters.
        for line in text.components(separatedBy: .newlines) {
            guard let i = line.firstIndex(of: "="), i > line.startIndex else { continue }
            var key = line[..<i].trimmingCharacters(in: .whitespaces).uppercased()
            if key.hasPrefix("+") { key.removeFirst() }
            guard !key.isEmpty, !key.hasPrefix("SN"), key.count <= 12 else { continue }
            out[key] = String(line[line.index(after: i)...].trimmingCharacters(in: .whitespaces).prefix(64))
        }
        return out
    }

    /// The decoded status answer.
    public struct Status: Equatable, Sendable {
        public var keys: [String: String]

        public init(_ keys: [String: String]) { self.keys = keys }

        /// BullSuper only treats buds as its own when the answer carries `CB=`.
        public var isHR: Bool { keys["CB"] != nil }
        /// `CB=<version>,<…>`: the version part, e.g. `05E_1562AE`.
        public var version: String? {
            keys["CB"].map { String($0.split(separator: ",", omittingEmptySubsequences: false)[0]).trimmingCharacters(in: .whitespaces) }
        }
        /// Version 02/04/14 builds have no noise control selection (BullSuper, via Studio).
        public var hasNoiseSelection: Bool? {
            version.map { v in !["02", "04", "14"].contains { v.contains($0) } }
        }
        public var battery: CloneBattery? { keys["CC"].map(HRBuild.battery) }
        public var noiseMode: CloneNoiseMode? { keys["CE"].flatMap { Int($0) }.flatMap(HRBuild.noiseMode) }
        /// 0…5 factory presets, 6 = custom EQ (from the Airoha SDK).
        public var eqPreset: Int? { keys["CH"].map(HRBuild.eqPreset) }
    }

    /// `CC=<L>,<R>,<Case>`; ≥ 128 = charging, 127 and 255 = not there.
    public static func battery(_ raw: String) -> CloneBattery {
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
        func level(_ i: Int) -> CloneBatteryLevel {
            guard i < parts.count, let n = parts[i], n >= 0, n != 127, n != 255 else {
                return CloneBatteryLevel(percent: nil, charging: false)
            }
            let charging = n >= 128
            let pct = charging ? n - 128 : n
            return pct <= 100 ? CloneBatteryLevel(percent: pct, charging: charging) : CloneBatteryLevel(percent: nil, charging: false)
        }
        return CloneBattery(left: level(0), right: level(1), case: level(2))
    }

    /// `CE=`: 0 ANC, 1 off, 2 transparency, 3 adaptive (BullSuper `DevFragment`, via Studio).
    public static func noiseMode(_ code: Int) -> CloneNoiseMode? {
        switch code {
        case 0: .anc
        case 1: .off
        case 2: .transparency
        case 3: .adaptive
        default: nil
        }
    }

    /// `CH=` is 1-based (1…7); 0-based here, 6 = custom.
    public static func eqPreset(_ raw: String) -> Int {
        guard let n = Int(raw.trimmingCharacters(in: .whitespaces)) else { return 0 }
        return min(6, max(0, n - 1))
    }

    public static let eqPresetNames = ["Balanced", "Bass Boost", "Soft Treble", "Vocal Boost", "Light Music",
                                       "Treble & Bass", "Custom"]
}
