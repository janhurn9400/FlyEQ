// Read-only support for two clone families without Flycc's RACE settings channel: Huilian (StarFun app, `C0`
// frames) and HR builds (BullSuper app, AT text). Both talk over classic SPP (0x1101), which apps can only open on
// the Mac and on Android; on iOS there is no SPP without MFi. Only the reads and the approved noise-control writes
// the maintainer signed off (2026-12-21: Huilian `C0 69 01`, HR `AT+CE=`) are ever built — EQ writes are not —
// (docs/protocol.md → "Huilian earbuds", "HR builds"); each family has its own guard, like `OutgoingGuard` for RACE.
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

    /// Approved noise-control write (2026-12-21): `C0 69 01 <code>` (StarFun `HomeActivity` set). The set codes differ
    /// from the `C0 59` read mapping: here `00` is wind-noise reduction, not off. Read-back is `C0 59`.
    public enum NoiseSet: UInt8, CaseIterable, Sendable {
        case windNoise = 0x00, anc = 0x01, transparency = 0x02, adaptive = 0x03

        public var label: String {
            switch self {
            case .windNoise: "Wind Noise Reduction"
            case .anc: "Noise Cancellation"
            case .transparency: "Transparency"
            case .adaptive: "Adaptive"
            }
        }

        public var frame: [UInt8] { [0xC0, 0x69, 0x01, rawValue] }
    }

    /// StarFun's handshake frame: `C0 01 3D` + 61 random bytes. It is an anti-clone challenge (the app verifies the
    /// device; the native `encryptData` cipher is the app's side, not ours), so FlyEQ sends it blind before a write to
    /// mirror StarFun, with no crypto and no need to check the reply. Fresh random bytes each call.
    public static let handshakePrefix: [UInt8] = [0xC0, 0x01, 0x3D]
    public static func handshakeFrame() -> [UInt8] {
        handshakePrefix + (0 ..< 61).map { _ in UInt8.random(in: 0 ... 255) }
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

    /// Allowlist for the Huilian channel: the `C0 <Read>` queries, the three… four approved `C0 69 01 <code>` noise
    /// writes, and the `C0 01 3D` + 61-byte handshake frame. Nothing else — no EQ writes, no other `C0 69` payload.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool {
            (frame.count == 2 && frame[0] == 0xC0 && Read(rawValue: frame[1]) != nil)
                || NoiseSet.allCases.contains { $0.frame == frame }
                || (frame.count == 64 && Array(frame[0 ..< 3]) == handshakePrefix)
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
    /// The status read BullSuper sends on every connect.
    public static let readStatus: [UInt8] = Array("AT+CB\r\n".utf8)
    /// Read-back of the current noise mode: `AT+CE` → `CE=<code>` (parsed by `parse`/`Status.noiseMode`).
    public static let readNoise: [UInt8] = Array("AT+CE\r\n".utf8)
    public static let timeout: Duration = .seconds(3)

    /// Approved noise-control write (2026-12-21): `AT+CE=<code>` + CRLF (BullSuper `DevFragment`). Codes match the
    /// `CE=` read mapping: 0 ANC, 1 off, 2 transparency, 3 adaptive. Read-back with `readNoise`.
    public enum NoiseSet: Int, CaseIterable, Sendable {
        case anc = 0, off = 1, transparency = 2, adaptive = 3

        public var label: String {
            switch self {
            case .anc: "Noise Cancellation"
            case .off: "Off"
            case .transparency: "Transparency"
            case .adaptive: "Adaptive"
            }
        }

        public var frame: [UInt8] { Array("AT+CE=\(rawValue)\r\n".utf8) }
    }
    /// Chip families HR builds run on (AirReps community table: Airoha 1562AE/E, a few 1563).
    public static let chipFamilies = ["AB1562", "AB1563"]

    /// The chip name FlyEQ read over RACE fits an HR build. TigerBuilder builds on the same chip match too, so only
    /// the `AT+CB` answer decides.
    public static func mightBeHR(chipName: String?) -> Bool {
        guard let chip = chipName?.uppercased() else { return false }
        return chipFamilies.contains { chip.hasPrefix($0) }
    }

    /// Allowlist for the AT channel: the two reads (`AT+CB`, `AT+CE`) and the four approved `AT+CE=<code>` noise
    /// writes. Nothing else — no sound-preset (`AT+CH`) or EQ writes.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool {
            frame == readStatus || frame == readNoise || NoiseSet.allCases.contains { $0.frame == frame }
        }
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

// MARK: - BES2600 (HBluetooth)

/// BES2600 clones (HBluetooth app, issue #13). Unlike Huilian and HR builds (classic SPP,
/// Mac/Android only), these buds publish BLE GATT services, so the read test can run on iPhone too. Built from static
/// findings in the decrypted HBluetooth binary (bes-lab/bes-findings.md); the values were probable at first, NOT verified
/// on real BES buds; since 2026-12-26 a tester's earbuds confirmed the four getters and the custom EQ. Written are only
/// the custom EQ (`BESEQ`) and the approved `Setting`s. Its own guard, like `OutgoingGuard` for RACE. Vectors: shared/fixtures/bes-reads.json.
public enum BES {
    /// Primary GATT service (probable). TX = write, RX = notify. UUIDs from the issue #13 report and the app binary.
    public static let serviceUUID = "01000100-0000-1000-8000-009078563412"
    public static let txUUID = "03000300-0000-1000-8000-009278563412"
    public static let rxUUID = "02000200-0000-1000-8000-009178563412"
    public static let timeout: Duration = .seconds(3)

    /// Frame envelope: `A5 00 <len> <body>`, where len = body length + 1 (one byte at offset 2).
    public static let prefix: [UInt8] = [0xA5, 0x00]

    /// The only commands ever sent: state getters. Body = command ID (u16 LE) + subcommand + `00 00`.
    /// The normal EQ (`0x0131`) is left out on purpose: both vendor apps send it to switch to the maker's EQ.
    public enum Read: CaseIterable, Sendable {
        case supportedFunctions, battery, noiseState, customEq

        var id: (cmd: UInt16, sub: UInt8) {
            switch self {
            case .supportedFunctions: (0x0105, 0x01)
            case .battery: (0x010F, 0x27)
            case .noiseState: (0x0141, 0x09)
            case .customEq: (0x0132, 0x10)
            }
        }

        public var label: String {
            switch self {
            case .supportedFunctions: "Supported functions"
            case .battery: "Battery"
            case .noiseState: "Noise mode"
            case .customEq: "EQ (custom)"
            }
        }

        public var frame: [UInt8] { BES.command(id.cmd, id.sub) }
    }

    /// Switches of the earbuds: `<cmd> 01 <sub> 00 01 <value>`. Both vendor apps (HBluetooth, Phoenix) build these
    /// frames the same way; nobody has sent them to real earbuds from FlyEQ yet. The current values are in the
    /// `supportedFunctions` reply (`State`).
    public enum Setting: CaseIterable, Sendable {
        case noise, wearDetection, gameMode

        var id: (cmd: UInt8, sub: UInt8) {
            switch self {
            case .noise: (0x12, 0x39)
            case .wearDetection: (0x15, 0x43)
            case .gameMode: (0x16, 0x07)
            }
        }

        var values: ClosedRange<UInt8> { self == .noise ? 0...2 : 0...1 }

        /// Noise mode: asked for by the maintainer 2026-12-28, only sent by test builds until a tester confirmed it
        /// (`BESControl.writable`). The others wait for their approval and are only shown.
        var isApproved: Bool { self == .noise }

        func frame(_ value: UInt8) -> [UInt8] {
            let f = BES.frame(body: [id.cmd, 0x01, id.sub, 0x00, 0x01, value])
            return f + [crc8Maxim(f)]
        }
    }

    /// What the `supportedFunctions` reply says: the levels and the state of the switches. Offsets from the Phoenix app;
    /// noise off, wear detection on and 100/100/100 fit the tester's earbuds (2026-12-28).
    public struct State: Equatable, Sendable {
        public let battery: Battery
        public let noise: NoiseControl?
        public let wearDetection: Bool?
        public let gameMode: Bool?

        public init?(_ reply: [UInt8]) {
            guard reply.count >= 19, replyCRCValid(reply), Int(reply[2]) == reply.count - 3, reply[3] == 0x05,
                  reply[4] == 0x02, Int(reply[7]) << 8 | Int(reply[8]) == reply.count - 10 else { return nil }
            func has(_ bit: UInt8) -> Bool { reply[9] >> bit & 1 == 1 }
            func isOn(_ at: Int) -> Bool? { reply[at] <= 1 ? reply[at] == 1 : nil }
            func level(_ at: Int) -> UInt8 { let v = reply[at] & 0x7F; return v <= 100 ? v : 0 }
            battery = Battery(right: level(11), left: level(10), case: level(12), flags: 0)
            noise = has(0) && Int(reply[13]) < BES.noiseModes.count ? BES.noiseModes[Int(reply[13])] : nil
            wearDetection = has(2) ? isOn(15) : nil
            gameMode = has(3) ? isOn(16) : nil
        }
    }

    /// Noise modes by their value on the wire.
    static let noiseModes: [NoiseControl] = [.off, .anc, .transparency]

    /// Wrap a command body in the `A5 00 <len>` envelope (no CRC). Mirrors the app's `getResultData:`.
    public static func frame(body: [UInt8]) -> [UInt8] {
        precondition(!body.isEmpty, "empty body")
        precondition(body.count + 1 <= 0xFF, "body too long for a one-byte length field")
        return prefix + [UInt8(body.count + 1)] + body
    }

    /// A getter: command ID (u16 LE) + subcommand + `00 00` (no parameters), framed and CRC-stamped.
    static func query(_ cmd: UInt16, _ sub: UInt8) -> [UInt8] {
        frame(body: [UInt8(cmd & 0xFF), UInt8(cmd >> 8), sub, 0x00, 0x00])
    }

    /// The exact bytes the app puts on the wire: `getResultData:` frame + one CRC byte (`assemblyData:`).
    /// Mirrors HBluetooth: every command goes through `assemblyData:`, which appends `crc8_maxin…` over the
    /// whole `A5…` frame. See bes-findings.md / docs/protocol.md.
    static func command(_ cmd: UInt16, _ sub: UInt8) -> [UInt8] {
        let f = query(cmd, sub)
        return f + [crc8Maxim(f)]
    }

    /// CRC-8/MAXIM (Dallas/Maxim 1-Wire; reflected, right-shift step `0x8C`, init 0). The app's `crc8_maxin…`.
    /// Confirmed on a real BES2600IHC reply (issue #13): the battery answer's last byte equals this CRC.
    public static func crc8Maxim(_ data: ArraySlice<UInt8>) -> UInt8 {
        var crc: UInt8 = 0
        for b in data {
            crc ^= b
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0x8C : (crc >> 1) }
        }
        return crc
    }
    public static func crc8Maxim(_ data: [UInt8]) -> UInt8 { crc8Maxim(data[...]) }

    /// A reply is valid when its last byte is the CRC-8/MAXIM of everything before it.
    public static func replyCRCValid(_ reply: [UInt8]) -> Bool {
        guard reply.count >= 2 else { return false }
        return reply.last == crc8Maxim(reply.dropLast())
    }

    /// Masks or unmasks a frame (`BESChannel`).
    static func masked(_ frame: [UInt8], key: UInt8) -> [UInt8] { frame.map { $0 ^ key } }

    /// Whether `frame` answers `command`: the same command with `02`. The battery comes as `21 01`, asked for or not.
    static func isReply(_ frame: [UInt8], to command: [UInt8]) -> Bool {
        guard frame.count > 4, command.count > 4 else { return false }
        return command == Read.battery.frame ? frame[3] == 0x21 : frame[3] == command[3] && frame[4] == 0x02
    }

    /// Read-only allowlist: exactly the four getter frames, nothing else.
    public enum Guard {
        public static func check(_ frame: [UInt8]) -> Bool { Read.allCases.contains { $0.frame == frame } }

        /// Everything that may go to BES earbuds: getters, approved switches, and EQs checked against the saved one.
        static func allows(_ frame: [UInt8], original: [UInt8]?) -> Bool {
            if check(frame) || checkSetting(frame) { return true }
            guard let original else { return false }
            return checkWriteBack(frame, of: original) || checkEQ(frame, of: original)
        }

        /// The approved switches, every byte fixed but the value.
        public static func checkSetting(_ frame: [UInt8]) -> Bool {
            Setting.allCases.contains { s in s.isApproved && s.values.contains { s.frame($0) == frame } }
        }

        /// Approved 2026-12-27: the custom EQ exactly as `reply`, read from these earbuds, holds it.
        public static func checkWriteBack(_ frame: [UInt8], of reply: [UInt8]) -> Bool {
            writeBackFrame(of: reply).map { $0 == frame } ?? false
        }

        /// Approved 2026-12-27, since 2026-12-28 also outside test builds: a custom EQ with values of our own, checked against `backup`, the
        /// earbuds' own EQ. Exactly ten peak bands within the ranges below, a total gain that only goes down, and no
        /// frequency louder than the loudest one of the backup.
        public static func checkEQ(_ frame: [UInt8], of backup: [UInt8]) -> Bool {
            guard let was = tunable(backup), frame.count == 181, replyCRCValid(frame),
                  frame.prefix(8).elementsEqual([0xA5, 0x00, 0xB2, 0x33, 0x01, 0x15, 0x00, 0xAC]),
                  let eq = parsePayload(Array(frame[8..<(frame.count - 1)])), eq.bands.count == bandCount else { return false }
            return eq.bands.allSatisfy {
                $0.type == 1 && gainRange.contains($0.gain) && frequencyRange.contains($0.frequency) && qRange.contains($0.q)
            }
                && eq.gainLeft >= minTotalGain && eq.gainRight >= minTotalGain
                && eq.gainLeft <= was.gainLeft && eq.gainRight <= was.gainRight
                && abs((was.gainLeft - eq.gainLeft) - (was.gainRight - eq.gainRight)) < 0.01
                && eq.peakDB + Double(eq.gainLeft) <= was.peakDB + Double(was.gainLeft) + 0.05
        }
    }

    static let bandCount = 10
    static let gainRange: ClosedRange<Float> = -12...12       // HBluetooth allows -30...30
    static let frequencyRange: ClosedRange<Float> = 20...20000
    static let qRange: ClosedRange<Float> = 0.3...5
    static let minTotalGain: Float = -5                       // the lowest HBluetooth offers

    /// The custom EQ of `reply` when FlyEQ can build on it: ten peak bands and values inside the ranges above.
    static func tunable(_ reply: [UInt8]) -> EQ? {
        guard let eq = parseEQ(reply), reply[3] == 0x32, eq.bands.count == bandCount,
              eq.bands.allSatisfy({ $0.type == 1 && gainRange.contains($0.gain) && frequencyRange.contains($0.frequency)
                  && qRange.contains($0.q) }),
              min(eq.gainLeft, eq.gainRight) >= minTotalGain, max(eq.gainLeft, eq.gainRight) <= -minTotalGain else { return nil }
        return eq
    }

    /// An EQ to send: the reply the earbuds give once they took it, and how much of the change fits (1 = all of it).
    struct Tuned: Sendable {
        let reply: [UInt8]
        let share: Double
    }

    /// The EQ of `backup` with `changes` on top, fitted into the ten bands. The total gain goes down far enough that no
    /// frequency gets louder than the loudest one was. When that takes more than the total gain can do, the changes are
    /// scaled down together. Without changes it is the backup, byte for byte.
    static func tuned(_ backup: [UInt8], changes: [PEQBand]) -> Tuned? {
        guard let was = tunable(backup) else { return nil }
        guard changes.contains(where: { $0.gain != 0 }) else { return Tuned(reply: backup, share: 1) }
        let base = was.responseDB, change = AirohaPEQ.responseDB(changes, at: PEQFit.grid)
        let room = Double(min(was.gainLeft, was.gainRight) - minTotalGain)
        var share = 1.0
        while share > 0.04 {
            let target = zip(base, change).map { $0 + share * $1 }
            if target.max()! - was.peakDB <= room, let reply = fitted(backup, was, target), let frame = setFrame(for: reply),
               Guard.checkEQ(frame, of: backup) {
                return Tuned(reply: reply, share: share)
            }
            share -= 0.05
        }
        return nil
    }

    private static func fitted(_ backup: [UInt8], _ was: EQ, _ target: [Double]) -> [UInt8]? {
        let starts: [[PEQBand]?] = [was.peqBands, nil]
        let best = starts.map { PEQFit.fit(target: target, bands: bandCount, start: $0, iterations: 120) }
            .min { PEQFit.rmsError($0, target: target) < PEQFit.rmsError($1, target: target) }!
        let bands = best.sorted { $0.frequency < $1.frequency }.map { b in
            EQ.Band(type: 1, gain: min(12, max(-12, Float((b.gain * 10).rounded() / 10))),
                    frequency: min(20000, max(20, Float(b.frequency.rounded()))),
                    q: min(5, max(0.3, Float((b.q * 100).rounded() / 100))))
        }
        let now = EQ(gainLeft: 0, gainRight: 0, bands: bands)
        // The fit ignores the overall level: bring it back, then stay under the old peak.
        let ear = zip(PEQFit.grid, zip(target, now.responseDB)).filter { (100...10000).contains($0.0) }.map { $0.1.0 - $0.1.1 }
        let level = min(0, ear.reduce(0, +) / Double(ear.count), was.peakDB - now.peakDB)
        let down = Float((level * 10).rounded(.down) / 10)
        var payload = bytes(was.gainLeft + down) + bytes(was.gainRight + down) + [UInt8(bandCount), 0, 0, 0]
        for b in bands { payload += [1, 0, 0, 0] + bytes(b.gain) + bytes(b.frequency) + bytes(b.q) }
        let framed = Array(backup[..<9]) + payload
        return framed + [crc8Maxim(framed)]
    }

    private static func bytes(_ v: Float) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v.bitPattern >> (8 * UInt32($0))) } }

    /// The set command that makes the earbuds report `reply`. The guards above decide whether it may go out.
    static func setFrame(for reply: [UInt8]) -> [UInt8]? { customEQPayload(reply).flatMap(setEQFrame) }

    /// Writes the custom EQ back unchanged. HBluetooth sends the same command whenever an EQ is picked
    /// (`setsCustomEqualizationWithArray:HasData:`).
    static func writeBackFrame(of reply: [UInt8]) -> [UInt8]? {
        customEQPayload(reply).flatMap(setEQFrame)
    }

    /// The payload of a valid `customEq` reply, byte for byte.
    private static func customEQPayload(_ reply: [UInt8]) -> [UInt8]? {
        guard let eq = parseEQ(reply), reply[3] == 0x32, !eq.bands.isEmpty else { return nil }
        return Array(reply[9..<(reply.count - 1)])
    }

    /// `33 01 15 <payload length u16 BE> <payload>`, framed with its checksum.
    private static func setEQFrame(_ payload: [UInt8]) -> [UInt8]? {
        let body: [UInt8] = [0x33, 0x01, 0x15, UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)] + payload
        guard body.count + 1 <= 0xFF else { return nil }
        let framed = frame(body: body)
        return framed + [crc8Maxim(framed)]
    }

    /// Mirror of HBluetooth's `getDeviceElectricityModelWithData:`: offsets 8/9/10, each masked with `0x7f` =
    /// left/right/case. The top bit's meaning is unknown (likely charging), so charging is reported false for now.
    /// Confirmed on a real BES2600IHC reply (issue #13): `A5 00 09 21 01 00 00 03 64 64 64 E7` → 100/100/100,
    /// and the trailing `E7` is the frame's CRC-8/MAXIM.
    public static func parseBattery(_ data: [UInt8]) -> CloneBattery? {
        guard data.count >= 11 else { return nil }
        func level(_ i: Int) -> CloneBatteryLevel {
            let pct = Int(data[i] & 0x7F)
            return pct <= 100 ? CloneBatteryLevel(percent: pct, charging: false)
                              : CloneBatteryLevel(percent: nil, charging: false)
        }
        return CloneBattery(left: level(8), right: level(9), case: level(10))
    }

    /// The EQ as the earbuds report it: a level per side and parametric bands.
    public struct EQ: Equatable, Sendable {
        public struct Band: Equatable, Sendable {
            /// Filter type as sent. 1 in every reply so far, probably a peak filter.
            public let type: UInt32
            public let gain: Float
            public let frequency: Float
            public let q: Float
        }

        public let gainLeft: Float
        public let gainRight: Float
        public let bands: [Band]

        var peqBands: [PEQBand] {
            bands.map { PEQBand(frequency: Double($0.frequency), gain: Double($0.gain), q: Double($0.q)) }
        }
        /// The bands on `PEQFit.grid`, without the total gain. Assumes the usual peak filter (RBJ, 48 kHz).
        var responseDB: [Double] { AirohaPEQ.responseDB(peqBands, at: PEQFit.grid) }
        var peakDB: Double { responseDB.max() ?? 0 }
    }

    /// The reply to `customEq`, or to the normal EQ command FlyEQ sent until 2026-12-28 (first real ones: issue #13, 2026-12-26). `A5 00 <len> <31|32> 02 <sub> 00
    /// <payload length u16 BE>`, then two float32 LE levels, the band count (u32 LE) and 16 bytes per band: type (u32),
    /// gain, frequency, Q (float32 LE). Nil unless checksum, lengths and band count fit exactly.
    public static func parseEQ(_ data: [UInt8]) -> EQ? {
        let head = 9, fixed = 12
        guard data.count > head + fixed, data.prefix(2).elementsEqual(prefix), Int(data[2]) == data.count - 3,
              replyCRCValid(data), data[3] == 0x31 || data[3] == 0x32, data[4] == 0x02 else { return nil }
        let payload = Array(data[head..<(data.count - 1)])
        guard Int(data[7]) << 8 | Int(data[8]) == payload.count else { return nil }
        return parsePayload(payload)
    }

    private static func parsePayload(_ payload: [UInt8]) -> EQ? {
        let fixed = 12
        guard payload.count > fixed else { return nil }
        func word(_ i: Int) -> UInt32 { (0..<4).reduce(UInt32(0)) { $0 | UInt32(payload[i + $1]) << (8 * UInt32($1)) } }
        func number(_ i: Int) -> Float { Float(bitPattern: word(i)) }
        let count = Int(word(8))
        guard count <= 64, payload.count == fixed + 16 * count else { return nil }
        let bands = (0..<count).map { n in
            let at = fixed + 16 * n
            return EQ.Band(type: word(at), gain: number(at + 4), frequency: number(at + 8), q: number(at + 12))
        }
        let numbers = [number(0), number(4)] + bands.flatMap { [$0.gain, $0.frequency, $0.q] }
        guard numbers.allSatisfy(\.isFinite) else { return nil }
        return EQ(gainLeft: number(0), gainRight: number(4), bands: bands)
    }

    /// GATT shows the BES service: the read test may be offered. Sends nothing.
    public static func canProbe(uuids: [String]) -> Bool {
        Set(uuids.map(UnknownDevice.normalizedUUID)).contains(UnknownDevice.normalizedUUID(serviceUUID))
    }
}
