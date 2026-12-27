import Foundation

/// Earbuds without the Airoha RACE channel (e.g. other chips in AirPods clones): what the system tells about them,
/// collected read only, so support for them can be judged later. Holds no commands. Part of the diagnostics JSON
/// (`unknownDevices`), same shape on every platform (Android mirror: `UnknownDevices.kt`).
public struct UnknownDevicesReport: Codable, Sendable, Equatable {
    /// How the devices were found: `connected` (connected to the system), `scan` (advertising nearby, picked by the
    /// user), `bonded` (Android: paired or connected audio devices).
    public var methods: [String]
    public var devices: [UnknownDevice]
    /// Optional, typed by the user: model name, where bought.
    public var earbuds: String?
    /// The user's answer to "Are these AirPods-style earbuds?" (`yes`, `unsure`; a `no` opens no issue).
    public var clone: String?

    public init(methods: [String], devices: [UnknownDevice], earbuds: String? = nil, clone: String? = nil) {
        self.methods = methods
        self.devices = devices
        self.earbuds = earbuds
        self.clone = clone
    }

    /// The user's answer to "Are these AirPods-style earbuds?" before a report can become an issue.
    public enum CloneAnswer: String, Sendable, CaseIterable {
        case yes, no, unsure
    }

    /// Whether the report may be opened as a GitHub issue. FlyEQ is made for AirPods-style clones with an Airoha chip;
    /// reports about brand headphones with other chips (issues #3, #4, #7, #8) can't lead to support. Saving the file
    /// stays possible in every case.
    public enum Gate: Equatable, Sendable {
        case open
        /// Every device in question has a chip FlyEQ will never control, e.g. `qualcomm`.
        case otherChip(String)
        /// The user said these are not AirPods-style earbuds.
        case notAClone
        /// An issue was already opened for these devices on this phone or Mac.
        case alreadyReported
    }

    /// The devices the report is about: those without RACE, the connected ones if there are any.
    public static func focus(_ devices: [UnknownDevice]) -> [UnknownDevice] {
        let candidates = devices.filter { !$0.race }
        let connected = candidates.filter { $0.connected == true }
        return connected.isEmpty ? candidates : connected
    }

    /// Keys that mark the focus devices as reported: their names, trimmed and lowercased.
    public static func reportKeys(_ devices: [UnknownDevice]) -> [String] {
        var seen: [String] = []
        for d in focus(devices) {
            let key = (d.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty, !seen.contains(key) { seen.append(key) }
        }
        return seen
    }

    /// One focus device condensed for a human reader: its name, the chip (if any) and whether a serial read actually
    /// answered on *this* device. Keeps a co-connected pair's answer tied to the pair it came from.
    public struct FocusSummary: Equatable, Sendable {
        public let name: String
        public let chip: String?
        /// A real protocol reply (hex) came back from this device's read.
        public let answered: Bool
        /// Identified by an actual read, not just a Bluetooth fingerprint — the strong signal.
        public var confirmedByRead: Bool { answered }
        /// A chip was guessed from GATT/advertised UUIDs but no read answered — the weak signal.
        public var guessedFromScanOnly: Bool { !answered && chip != nil }
    }

    /// A probe value that is an actual reply: a non-empty hex string. Excludes "no answer", "could not connect: …"
    /// and human-readable labels, so a device only counts as having answered when real bytes came back.
    public static func isHexReply(_ value: String) -> Bool {
        let t = value.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && t.allSatisfy { $0.isHexDigit || $0 == " " }
    }

    /// Per-device identification for the focus devices, so a report reader never has to guess which earbuds a read
    /// answer belongs to (issue #13: a co-connected "AirPods Pro" pair answered while the target BES2600 did not).
    public func focusSummaries() -> [FocusSummary] {
        Self.focus(devices).map { d in
            let answered = d.probe?.values.contains(where: Self.isHexReply) ?? false
            let name = (d.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return FocusSummary(name: name.isEmpty ? "(unnamed)" : name, chip: d.guess, answered: answered)
        }
    }

    /// True when the focus spans more than one physically distinct pair (by name). Then a read answer must be matched
    /// to its device by name, not assumed to belong to the earbuds the report is about.
    public var focusSpansMultipleDevices: Bool {
        let names = Set(Self.focus(devices)
            .map { ($0.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty })
        return names.count > 1
    }

    /// Human-friendly chip name for a `guess` value, or nil.
    public static func chipLabel(_ chip: String?) -> String? {
        switch chip {
        case "xiaobai": return "Bluetrum (XiaoBai)"
        case "huilian": return "Huilian"
        case "bes": return "Bestechnic (BES)"
        case "qualcomm": return "Qualcomm"
        case .some(let other): return other
        case .none: return nil
        }
    }

    /// A short markdown block for the GitHub issue body: one line per focus device with how it was identified, plus a
    /// warning when several pairs were connected at once. Empty when there are no focus devices.
    public func deviceSummaryMarkdown() -> String {
        let summaries = focusSummaries()
        guard !summaries.isEmpty else { return "" }
        var lines = ["**Devices read:**"]
        for s in summaries {
            let chip = Self.chipLabel(s.chip)
            let desc: String
            if s.answered, let chip { desc = "\(chip), confirmed by read" }
            else if s.answered { desc = "answered a read (chip not identified)" }
            else if let chip { desc = "\(chip) — guessed from the Bluetooth fingerprint, no read answer" }
            else { desc = "no read answer" }
            lines.append("- \(s.name) — \(desc)")
        }
        if focusSpansMultipleDevices {
            lines.append("")
            lines.append("> [!IMPORTANT]")
            lines.append("> More than one pair of earbuds was connected. Match each result to its earbuds by name: a read answer belongs to the device listed beside it, not necessarily to the earbuds this report is about.")
        }
        return lines.joined(separator: "\n") + "\n\n"
    }

    /// `clone` nil = not answered yet; the issue button stays disabled until then, but the gate is still `open`.
    public static func gate(devices: [UnknownDevice], clone: CloneAnswer?, reported: Set<String>) -> Gate {
        let focus = focus(devices)
        if let chip = focus.first?.guess, UnknownDevice.foreignChips.contains(chip),
           focus.allSatisfy({ $0.guess == chip }) {
            return .otherChip(chip)
        }
        if clone == .no { return .notAClone }
        let keys = reportKeys(devices)
        if !keys.isEmpty, keys.allSatisfy(reported.contains) { return .alreadyReported }
        return .open
    }
}

/// One device. Android fills `deviceClass`, `type` and `uuids` (SDP cache); iOS/macOS fill `services` (GATT),
/// `deviceInfo` and, for scanned devices, the advertisement fields. No addresses or identifiers.
public struct UnknownDevice: Codable, Sendable, Equatable {
    public var name: String?
    /// `connected`, `scan` or `bonded`.
    public var source: String
    /// Connected for audio right now (Android) or connected to the system (Apple).
    public var connected: Bool?
    /// The device offers the Airoha RACE service (GATT) or SPP UUID.
    public var race: Bool
    /// Android: Bluetooth class of device as hex, e.g. `0x240404`.
    public var deviceClass: String?
    /// Android: `classic`, `le`, `dual` or `unknown`.
    public var type: String?
    /// Android: SDP UUIDs from the system cache. Apple: service UUIDs in the advertisement.
    public var uuids: [String]?
    /// Apple: GATT services with their characteristics (discovered, never read except Device Information).
    public var services: [GATTService]?
    /// Apple: Device Information Service strings (manufacturer, model, firmware …) and PnP ID (hex).
    public var deviceInfo: [String: String]?
    /// Apple scan: manufacturer data from the advertisement (hex; the first two bytes are the company ID, LE).
    public var manufacturerData: String?
    public var rssi: Int?
    /// What went wrong while inspecting it (connect refused, timeout).
    public var error: String?
    /// Chip family guessed without sending anything, e.g. `huilian` (Android).
    public var guess: String?
    /// Harmless read test (Huilian `C0` reads, Android): command → answer hex, or "no answer".
    public var probe: [String: String]?

    public init(name: String?, source: String, connected: Bool? = nil, race: Bool = false, deviceClass: String? = nil,
                type: String? = nil, uuids: [String]? = nil, services: [GATTService]? = nil,
                deviceInfo: [String: String]? = nil, manufacturerData: String? = nil, rssi: Int? = nil,
                error: String? = nil) {
        self.name = name
        self.source = source
        self.connected = connected
        self.race = race
        self.deviceClass = deviceClass
        self.type = type
        self.uuids = uuids
        self.services = services
        self.deviceInfo = deviceInfo
        self.manufacturerData = manufacturerData
        self.rssi = rssi
        self.error = error
    }

    /// The Airoha RACE GATT service and the Airoha SPP UUID, normalized.
    public static let raceUUIDs: Set<String> = [
        normalizedUUID("5052494D-2DAB-0341-6972-6F6861424C45"),
        normalizedUUID("00000000-0000-0000-0099-AABBCCDDEEFF"),
    ]

    /// GATT service of the StarFun SDK (Huilian earbuds, "Buds → App"), from the StarFun APK. Specific to it, unlike the
    /// generic `FFF0` service next to it. See docs/protocol.md → "StarFun APK".
    public static let starFunService = "fff00000-e8a5-bfe5-ae89-e7bb85e8819a"

    /// Name Huilian earbuds advertise over BLE, whatever they are called for audio (an owner's report, AirReps Studio #60).
    public static let starFunName = "StarFun BLE"

    public static func isStarFun(name: String?) -> Bool {
        name?.lowercased().hasPrefix(starFunName.lowercased()) == true
    }

    /// Own service of the XiaoBai earbuds (Jenny Pro 3 SE, issue #6): no RACE, no companion app, not supported.
    public static let xiaoBaiService = "4715650b-5e9d-4ac2-b898-a4fc0aa5df78"

    /// Qualcomm (formerly CSR) UUIDs all end in this base, e.g. the GAIA control service `00001100-d102-…` and the
    /// `eb04…eb07` services of the SOUNDPEATS H3 (issues #3, #4). Airoha clones don't have them.
    public static let qualcommBase = "-d102-11e1-9b23-00025b00a5a5"

    /// Chip families FlyEQ will never control: a report about them opens no issue.
    public static let foreignChips: Set<String> = ["qualcomm"]

    /// Chip family guessed from GATT services, advertised UUIDs or the BLE name, without sending anything.
    public static func gattGuess(services: [GATTService]?, uuids: [String]? = nil, name: String? = nil) -> String? {
        let all = Set(((services ?? []).map(\.uuid) + (uuids ?? [])).map(normalizedUUID))
        if all.contains(starFunService) { return "huilian" }
        if all.contains(xiaoBaiService) { return "xiaobai" }
        if all.contains(normalizedUUID(BES.serviceUUID)) { return "bes" }
        if all.contains(where: { $0.hasSuffix(qualcommBase) }) { return "qualcomm" }
        if isStarFun(name: name) { return "huilian" }
        return nil
    }

    /// Lowercase 128-bit form; 16- and 32-bit short forms are expanded with the Bluetooth base UUID.
    public static func normalizedUUID(_ s: String) -> String {
        let lower = s.lowercased()
        switch lower.count {
        case 4: return "0000\(lower)-0000-1000-8000-00805f9b34fb"
        case 8: return "\(lower)-0000-1000-8000-00805f9b34fb"
        default: return lower
        }
    }
}

public struct GATTService: Codable, Sendable, Equatable {
    public var uuid: String
    public var primary: Bool
    public var characteristics: [GATTCharacteristic]

    public init(uuid: String, primary: Bool, characteristics: [GATTCharacteristic]) {
        self.uuid = uuid
        self.primary = primary
        self.characteristics = characteristics
    }
}

public struct GATTCharacteristic: Codable, Sendable, Equatable {
    public var uuid: String
    /// Property names, e.g. `read`, `write`, `writeWithoutResponse`, `notify`.
    public var properties: [String]

    public init(uuid: String, properties: [String]) {
        self.uuid = uuid
        self.properties = properties
    }

    /// Names for the GATT characteristic property bits (Core Spec Vol 3 Part G 3.3.1.1, plus CoreBluetooth's
    /// encryption-required flags), in bit order.
    public static func propertyNames(_ raw: UInt) -> [String] {
        let names: [(UInt, String)] = [
            (0x01, "broadcast"), (0x02, "read"), (0x04, "writeWithoutResponse"), (0x08, "write"),
            (0x10, "notify"), (0x20, "indicate"), (0x40, "authenticatedSignedWrites"), (0x80, "extendedProperties"),
            (0x100, "notifyEncryptionRequired"), (0x200, "indicateEncryptionRequired"),
        ]
        return names.filter { raw & $0.0 != 0 }.map(\.1)
    }
}
