// Flycc vendor channel inside RACE id 0x2100 (AB1571AM). See docs/protocol.md.
// Sources: iOS capture 2026-12-03, live tests with tools/race_cli.py, sonabud PROTOCOL.md §11.

public enum RaceID {
    public static let vendor: UInt16 = 0x2100
    public static let nvkeyRead: UInt16 = 0x0A00
    public static let targets: UInt16 = 0x0D00
    /// Airoha DSP_REALTIME_PEQ: custom EQ curve, RAM only (verified 2026-12-03).
    public static let peqRealtime: UInt16 = 0x0E03
    /// Airoha SDK RACE_GET_MMI_COMMON_CONFIG (AB1568 branch), read only. Payload: module id u16 LE.
    public static let mmiConfigGet: UInt16 = 0x2C83
    /// Airoha SDK RACE_GET_A2DP_PARAMETER: codec, bit rate, latency of the audio stream (read only, `AudioLink`).
    public static let audioLink: UInt16 = 0x0CCF
    /// Airoha SDK RACE_GET_BUILD_VERSION_INFO: board, SDK version, build time (read only, `BuildInfo`).
    public static let buildInfo: UInt16 = 0x1E08
    // Custom EQ slots, as Flycc Android saves them (verified with the CLI 2026-12-05, PEQSlots.swift).
    public static let nvkeyWrite: UInt16 = 0x0A01
    public static let nvkeyPrepare: UInt16 = 0x0A03
    /// Relay to the partner bud: partner address (2 bytes from 0x0D00) + inner frame; answer as indication.
    public static let relay: UInt16 = 0x0D01
    public static let peqGroupApply: UInt16 = 0x09FD
    public static let eqSelect: UInt16 = 0x0900
    public static let eqCurrent: UInt16 = 0x0901
}

public enum VendorSub {
    public static let info: UInt8 = 0x09
    public static let settings: UInt8 = 0x0A
    public static let status: UInt8 = 0x0D
    public static let challenge: UInt8 = 0x0E
    public static let set: UInt8 = 0x0F
}

/// Setting ids used with `0F <id> 00 00 <value>`.
public enum SettingID {
    public static let wearDetection: UInt8 = 0x01
    public static let ancFilter: UInt8 = 0x08
    public static let noiseControl: UInt8 = 0x09
    public static let eqPreset: UInt8 = 0x0A
    public static let gameMode: UInt8 = 0x0B
    public static let windNoise: UInt8 = 0x10
    public static let headTracking: UInt8 = 0x14
    public static let conversationAwareness: UInt8 = 0x21
}

public enum NoiseControl: UInt8, CaseIterable, Sendable, Identifiable {
    case off = 1, anc = 2, transparency = 3, adaptive = 4
    public var id: UInt8 { rawValue }
    public var displayName: String {
        switch self {
        case .off: "Off"
        case .anc: "ANC"
        case .transparency: "Transparency"
        case .adaptive: "Adaptive"
        }
    }
}

public enum EQPreset: UInt8, CaseIterable, Sendable, Identifiable {
    case slEQ = 0, pureVoice = 1, electricSound = 2, hiFi = 3, ultraBass = 4
    public var id: UInt8 { rawValue }
    public var displayName: String {
        switch self {
        case .slEQ: "SL EQ"
        case .pureVoice: "Pure Voice"
        case .electricSound: "Electric Sound"
        case .hiFi: "HiFi"
        case .ultraBass: "Ultra Bass"
        }
    }
}

public enum ANCFilter: UInt8, CaseIterable, Sendable {
    case traffic = 1, indoor = 2, meditation = 3
    public var displayName: String {
        switch self {
        case .traffic: "Traffic"
        case .indoor: "Indoor"
        case .meditation: "Meditation"
        }
    }
}

/// Further Flycc settings (`0F <id> 00 00 <value>`). In the `0A` settings array the value sits at
/// index = setting id (hypothesis, consistent with noise control 9, ANC filter 8, head tracking 20 and the
/// conversation awareness change at 33; see docs/protocol.md). Writing needs approval per id in `OutgoingGuard`.
public enum BudsOption: UInt8, CaseIterable, Sendable, Identifiable {
    case wearDetection = 0x01
    case ancFilter = 0x08
    case gameMode = 0x0B
    case windNoise = 0x10
    case headTracking = 0x14
    case conversationAwareness = 0x21
    // Flycc Android capture 2026-12-05, verified with the CLI the same day (docs/protocol.md).
    case pressSensitivityLeft = 0x11
    case pressSensitivityRight = 0x12
    case pressTiming = 0x13
    case windSensitivity = 0x16
    case endCall = 0x1A

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .wearDetection: "Wear detection"
        case .ancFilter: "ANC filter"
        case .gameMode: "Low-latency mode"
        case .windNoise: "Wind noise reduction"
        case .headTracking: "Head Tracking"
        case .conversationAwareness: "Conversation Awareness"
        case .pressSensitivityLeft: "Left Stem Sensitivity"
        case .pressSensitivityRight: "Right Stem Sensitivity"
        case .pressTiming: "Press Timing"
        case .windSensitivity: "Wind Sensitivity"
        case .endCall: "End Call"
        }
    }

    public var detail: String {
        switch self {
        case .wearDetection: "Pauses playback when an earbud is taken out."
        case .ancFilter: "Tuning of active noise cancellation."
        case .gameMode: "Lowers audio latency, for example for games and videos. May reduce connection stability."
        case .windNoise: "Reduces wind noise on the outer microphones."
        case .headTracking: "Spatial audio: the sound follows your head or stays fixed."
        case .conversationAwareness: "Lowers the volume and turns on transparency as soon as you speak."
        case .pressSensitivityLeft, .pressSensitivityRight: "How firmly you need to press the stem. Default 75 %."
        case .pressTiming: "How quickly double and triple presses must be, and how long press and hold takes."
        case .windSensitivity: "When wind noise reduction kicks in."
        case .endCall: "Which press ends a call."
        }
    }

    /// Default of the press sensitivity ("Reset" in Flycc).
    public static let pressSensitivityDefault: UInt8 = 75
    /// Range the press sensitivity was seen and tested in (Flycc's slider, 50–100 %).
    public static let pressSensitivityRange: ClosedRange<UInt8> = 50...100
    /// Press timing byte: low nibble press speed, high nibble long press, each 0 (faster/shorter) … 2.
    public static func pressTiming(speed: UInt8, longPress: UInt8) -> UInt8 { longPress << 4 | speed }

    /// Values with their names. The first value of an on/off option is "off".
    public var choices: [(value: UInt8, name: String)] {
        switch self {
        case .wearDetection, .gameMode, .windNoise: [(0, "Off"), (1, "On")]
        case .ancFilter: ANCFilter.allCases.map { ($0.rawValue, $0.displayName) }
        case .headTracking: [(1, "Off"), (2, "Head tracked"), (3, "Fixed")]
        // 01 = on (capture: set to 01, read back 01). 02 stood there before it was switched on: off, unconfirmed.
        case .conversationAwareness: [(2, "Off"), (1, "On")]
        case .pressSensitivityLeft, .pressSensitivityRight:
            Self.pressSensitivityRange.map { ($0, "\($0) %") }
        case .pressTiming:
            (0...2).flatMap { long in (0...2).map { speed in (Self.pressTiming(speed: UInt8(speed), longPress: UInt8(long)), "\(speed)/\(long)") } }
        case .windSensitivity: [(0, "Low"), (1, "Medium"), (2, "High")]
        case .endCall: [(0, "Press Once"), (1, "Press Twice")]
        }
    }

    /// On/off options are shown as switches.
    public var isToggle: Bool { choices.count == 2 && choices[1].name == "On" }
    public var onValue: UInt8? { isToggle ? choices[1].value : nil }
    public var offValue: UInt8? { isToggle ? choices[0].value : nil }
}

public struct Level: Equatable, Sendable {
    public let percent: Int
    public let charging: Bool

    public init(byte: UInt8) {
        percent = Int(byte & 0x7F)
        charging = byte & 0x80 != 0
    }
}

public struct Battery: Equatable, Sendable {
    public let left: Level
    public let right: Level
    public let caseLevel: Level
    public let lidOpen: Bool

    /// From `<right> <left> <case> <flags>`.
    init(right r: UInt8, left l: UInt8, case c: UInt8, flags: UInt8) {
        left = Level(byte: l)
        right = Level(byte: r)
        caseLevel = Level(byte: c)
        lidOpen = flags & 0x80 != 0
    }
}

/// The settings array returned by `0x2100 / 0A` (payload incl. the leading 0A).
public struct DeviceSettings: Equatable, Sendable {
    public static let noiseControlIndex = 9
    public static let ancFilterIndex = 8
    /// High nibble: number of EQ groups (5 factory presets, +1 per custom slot ever saved), low nibble: the selected
    /// group, 0-based (seen 0x50 + preset before any slot existed, 0x92/0x96 with 9 groups, 2026-12-05).
    public static let eqPresetIndex = 10

    public let raw: [UInt8]

    public init(raw: [UInt8]) { self.raw = raw }

    /// A BES2600 pair's switches at the places the Flycc settings use; `FF` = unknown or not there.
    init(bes state: BES.State) {
        var raw = [UInt8](repeating: 0xFF, count: 12)
        raw[0] = VendorSub.settings
        raw[Int(BudsOption.wearDetection.rawValue)] = state.wearDetection.map { $0 ? 1 : 0 } ?? 0xFF
        raw[Self.noiseControlIndex] = state.noise?.rawValue ?? 0xFF
        raw[Int(BudsOption.gameMode.rawValue)] = state.gameMode.map { $0 ? 1 : 0 } ?? 0xFF
        self.raw = raw
    }

    public var noiseControl: NoiseControl? { byte(Self.noiseControlIndex).flatMap(NoiseControl.init) }
    public var ancFilter: ANCFilter? { byte(Self.ancFilterIndex).flatMap(ANCFilter.init) }
    public var eqPreset: EQPreset? {
        eqSelection.flatMap { $0 <= EQPreset.allCases.count ? EQPreset(rawValue: UInt8($0 - 1)) : nil }
    }

    /// The selected EQ group as `0x0900` counts it: 1–5 factory presets, 6+ custom slots.
    public var eqSelection: Int? {
        guard let b = byte(Self.eqPresetIndex) else { return nil }
        let groups = Int(b >> 4), index = Int(b & 0x0F)
        // The Max V3 TB leaves its hidden fourth factory group out of the count: with a custom slot playing it reports
        // 0x44 (4 groups, index 4; tester's report 2026-12-25), so an index equal to the count is valid.
        guard Self.groupRange.contains(groups), index <= groups else { return nil }
        return index + 1
    }

    /// EQ groups the settings byte announces: AB1571AM 5 + 4 custom slots, the Max V3 TB (AB1562E) only 3.
    static let groupRange = 3...9

    /// How many factory presets the buds have (high nibble of the EQ byte, at most the five FlyEQ knows). On the old
    /// layout saved custom slots are counted too: use `BudsSession.eqPresetCount`, which takes them out.
    public var eqPresetCount: Int? {
        guard let b = byte(Self.eqPresetIndex), Self.groupRange.contains(Int(b >> 4)) else { return nil }
        return min(Int(b >> 4), EQPreset.allCases.count)
    }

    /// Layout of the Flycc settings answer as on AB1571AM: long enough for all known indices, noise control and
    /// EQ preset readable. Used to allow experimental writes on other chips.
    public var looksLikeFlycc: Bool {
        raw.count > Self.eqPresetIndex && raw.first == VendorSub.settings && noiseControl != nil && eqSelection != nil
    }

    /// The full AB1571AM layout (every known setting index present, 5 or more EQ groups). Custom EQ on unverified chips
    /// needs it; a shorter layout such as the Max V3 TB's (31 bytes, 3 groups) only gets noise, presets and options.
    public var hasFullFlyccLayout: Bool {
        looksLikeFlycc && raw.count > Int(BudsOption.conversationAwareness.rawValue) && (eqPresetCount ?? 0) >= 5
    }

    /// Raw value of a further setting (index = setting id, see `BudsOption`).
    public func value(_ option: BudsOption) -> UInt8? { byte(Int(option.rawValue)) }

    /// On/off state of a switch option; nil if unknown or not a switch.
    public func isOn(_ option: BudsOption) -> Bool? {
        guard let v = value(option), let on = option.onValue else { return nil }
        return v == on
    }

    /// (index, before, after) of every byte that differs.
    public func diff(to other: DeviceSettings) -> [(index: Int, before: Int, after: Int)] {
        (0..<max(raw.count, other.raw.count)).compactMap { i in
            let a = byte(i).map(Int.init) ?? -1
            let b = other.byte(i).map(Int.init) ?? -1
            return a == b ? nil : (i, a, b)
        }
    }

    private func byte(_ i: Int) -> UInt8? { i < raw.count ? raw[i] : nil }
}

/// Everything we understand about a received frame.
public enum FlyccMessage: Equatable, Sendable {
    case battery(Battery)
    case settings(DeviceSettings)
    case setAck(setting: UInt8, ok: Bool)
    case noiseControlChanged(NoiseControl)
    case gameModeChanged(Bool)
    case statusEvent(UInt8)
    case info([UInt8])
    case nvkeyValue([UInt8])
    /// Answer to `0x0E03`: status 00 = accepted.
    case peqAck(ok: Bool)
    case other(RacePacket)

    public init(_ p: RacePacket) {
        let d = p.payload
        guard p.type != .command, p.type != .commandNoResponse else {
            self = .other(p)
            return
        }
        if p.id == RaceID.peqRealtime {
            self = .peqAck(ok: d.first == 0x00)
            return
        }
        if p.id == RaceID.nvkeyRead {
            self = .nvkeyValue(d.count > 2 ? Array(d[2...]) : [])
            return
        }
        guard p.id == RaceID.vendor, let sub = d.first else {
            self = .other(p)
            return
        }
        switch sub {
        case VendorSub.status where d.count >= 6 && (d[1] == 0x00 || d[1] == 0x05):
            self = .battery(Battery(right: d[2], left: d[3], case: d[4], flags: d[5]))
        case VendorSub.status where d.count >= 3 && d[1] == 0x08:
            self = NoiseControl(rawValue: d[2]).map(FlyccMessage.noiseControlChanged) ?? .statusEvent(d[1])
        case VendorSub.status where d.count >= 7 && d[1] == 0x01:
            // AB1562E (Max V3 TB): `0D 01 <R> <L> <case> <flags> <mode> 00`, pushed when the mode changes on the
            // headphones or from the phone's Control Center; Off is not pushed. AB1571AM never sends `0D 01`.
            self = NoiseControl(rawValue: d[6]).map(FlyccMessage.noiseControlChanged) ?? .statusEvent(d[1])
        case VendorSub.status where d.count >= 3 && d[1] == 0x07:
            self = .gameModeChanged(d[2] != 0)
        case VendorSub.status where d.count >= 2:
            self = .statusEvent(d[1])
        case VendorSub.settings where d.count > DeviceSettings.eqPresetIndex:
            self = .settings(DeviceSettings(raw: d))
        case VendorSub.set where d.count >= 5:
            self = .setAck(setting: d[1], ok: d[2] == 0x01 && d[3] == 0x00 && d[4] == 0x00)
        case VendorSub.info:
            self = .info(d)
        default:
            self = .other(p)
        }
    }

    /// The battery part at the end of the `09` info answer has the same layout as the status push.
    public static func battery(fromInfo d: [UInt8]) -> Battery? {
        guard d.first == VendorSub.info, d.count >= 12 else { return nil }
        let n = d.count
        return Battery(right: d[n - 4], left: d[n - 3], case: d[n - 2], flags: d[n - 1])
    }
}

/// Frames the app sends. Every one of them must pass `OutgoingGuard`.
public enum FlyccCommand {
    /// `0x2100 / 09`: device info. Flycc on iOS sends prj = 0x45.
    public static func requestInfo(prj: UInt8 = 0x45) -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.vendor, payload: [VendorSub.info, 0x44, prj, 0x56, 0x49, 0x43, prj])
    }

    /// `0x2100 / 0A`: read all settings. Starts the 0D status push.
    public static func requestSettings() -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.vendor, payload: [VendorSub.settings])
    }

    /// `0x0A00`: read an NVKEY (read only).
    public static func requestNVKey(_ key: UInt16, maxLength: UInt16 = 1000) -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.nvkeyRead,
                         payload: [UInt8(key & 0xFF), UInt8(key >> 8), UInt8(maxLength & 0xFF), UInt8(maxLength >> 8)])
    }

    public static func set(_ noise: NoiseControl) -> [UInt8] { set(setting: SettingID.noiseControl, value: noise.rawValue) }
    public static func set(_ preset: EQPreset) -> [UInt8] { set(setting: SettingID.eqPreset, value: preset.rawValue) }
    public static func set(_ option: BudsOption, value: UInt8) -> [UInt8] { set(setting: option.rawValue, value: value) }

    /// `0x2C83`: read one MMI config module (SDK AB1568 branch, read only).
    public static func requestMMIConfig(_ module: UInt16) -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.mmiConfigGet, payload: [UInt8(module & 0xFF), UInt8(module >> 8)])
    }

    /// `0x0CCF`: audio stream info (read only, no payload).
    public static func requestAudioLink() -> [UInt8] { RaceFrame.encode(type: .command, id: RaceID.audioLink, payload: []) }

    /// `0x1E08`: firmware build info (read only, no payload).
    public static func requestBuildInfo() -> [UInt8] { RaceFrame.encode(type: .command, id: RaceID.buildInfo, payload: []) }

    /// `0x0E03`: custom EQ curve (DSP realtime PEQ, RAM only). Coefficients for 44.1 and 48 kHz.
    /// Replaces the active preset curve until a preset is selected again.
    public static func realtimePEQ(_ bands: [PEQBand], masterGain: Double = 0) throws(PEQError) -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.peqRealtime,
                         payload: try AirohaPEQ.realtimePayload(bands, masterGain: masterGain))
    }

    /// `0x2100 / 0F <setting> 00 00 <value>`, byte layout exactly as Flycc on iOS.
    /// Internal: public callers go through the typed builders above.
    static func set(setting: UInt8, value: UInt8) -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.vendor, payload: [VendorSub.set, setting, 0x00, 0x00, value])
    }
}
