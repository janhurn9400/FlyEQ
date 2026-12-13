import Foundation

/// Settings in Flycc's `0A` settings array that FlyEQ can show but not change (read only, 2026-12-13).
///
/// Ids and value names from AirReps Studio (MIT; `src/lib/yfy.ts`, `src/tabs/ControlsTab.tsx`, which cite Flycc's
/// `SettingFragment`), checked against the settings arrays of an AB1571AM (S705) and a Max V3 TB (H25). The value sits at
/// index = setting id, like `BudsOption`. Nothing here is written: changing one of these needs a test with the CLI on a
/// real model first and an approved write (CLAUDE.md rules 3 and 6). `0xFF` = the model does not have the setting; the
/// capability bits of the `0x2100/09` info answer hide more, like Flycc does.
public enum ExtraSetting: String, CaseIterable, Sendable, Identifiable {
    // Controls (stems; not on the Max)
    case doubleTapLeft, doubleTapRight
    case pressAndHoldLeft, pressAndHoldRight
    case tripleTapLeft, tripleTapRight
    case fiveTapsLeft, fiveTapsRight
    case touchWhileWorn
    case inEarSensitivityLeft, inEarSensitivityRight
    // Features
    case heySiri, connectionPopup, caseChime, headGestures, multipoint, multipointSwitching
    case adaptiveANC, vividTransparency
    // Max only
    case digitalCrown, ancButton

    public var id: String { rawValue }

    /// Index in the settings array (= Flycc setting id).
    public var index: Int {
        switch self {
        case .heySiri: 2
        case .connectionPopup: 3
        case .doubleTapLeft: 4
        case .doubleTapRight: 5
        case .pressAndHoldLeft: 6
        case .pressAndHoldRight: 7
        case .tripleTapLeft: 12
        case .tripleTapRight: 13
        case .fiveTapsLeft: 14
        case .fiveTapsRight: 15
        case .multipointSwitching: 21
        case .caseChime: 23
        case .digitalCrown: 24
        case .ancButton: 25
        case .adaptiveANC: 28
        case .vividTransparency: 29
        case .touchWhileWorn: 30
        case .inEarSensitivityLeft: 31
        case .inEarSensitivityRight: 32
        case .headGestures: 34
        case .multipoint: 36
        }
    }

    public enum Group: String, Sendable { case controls, features, headphones }

    public var group: Group {
        switch self {
        case .doubleTapLeft, .doubleTapRight, .pressAndHoldLeft, .pressAndHoldRight, .tripleTapLeft, .tripleTapRight,
             .fiveTapsLeft, .fiveTapsRight, .touchWhileWorn, .inEarSensitivityLeft, .inEarSensitivityRight: .controls
        case .digitalCrown, .ancButton: .headphones
        default: .features
        }
    }

    /// English title (the apps localize it).
    public var title: String {
        switch self {
        case .doubleTapLeft: "Double Tap Left"
        case .doubleTapRight: "Double Tap Right"
        case .pressAndHoldLeft: "Press and Hold Left"
        case .pressAndHoldRight: "Press and Hold Right"
        case .tripleTapLeft: "Triple Tap Left"
        case .tripleTapRight: "Triple Tap Right"
        case .fiveTapsLeft: "Five Taps Left"
        case .fiveTapsRight: "Five Taps Right"
        case .touchWhileWorn: "Touch Only While Worn"
        case .inEarSensitivityLeft: "In-Ear Sensitivity Left"
        case .inEarSensitivityRight: "In-Ear Sensitivity Right"
        case .heySiri: "Hey Siri"
        case .connectionPopup: "Connection Pop-up"
        case .caseChime: "Case Sound"
        case .headGestures: "Head Gestures"
        case .multipoint: "Multipoint"
        case .multipointSwitching: "Multipoint Switching"
        case .adaptiveANC: "Adaptive Noise Cancellation"
        case .vividTransparency: "Vivid Transparency"
        case .digitalCrown: "Digital Crown"
        case .ancButton: "Noise Control Button"
        }
    }

    /// Flycc's press-and-hold list (`PressSensor_Control_Pro2`): value = index.
    static let pressAndHold = ["Voice Control", "ANC / Transparency", "ANC / Off / Transparency",
                               "Off / Transparency / Adaptive", "Off / Adaptive / ANC", "Transparency / Adaptive / ANC",
                               "Off / Transparency", "Off / Adaptive", "Off / ANC", "Transparency / Adaptive",
                               "Adaptive / ANC", "Off / Transparency / Adaptive / ANC"]
    static let doubleTap = ["Voice Control", "Play / Pause", "Next Track", "Previous Track", "Off"]
    static let tripleTap = ["Off", "ANC / Transparency", "ANC / Off / Transparency"]
    static let fiveTaps = ["Off", "Low-latency mode on/off"]
    static let ancButtonNames = ["ANC / Off", "Transparency / Off", "ANC / Transparency", "ANC / Off / Transparency"]
    static let digitalCrownNames = ["Back to Front", "Front to Back"]
}

/// One setting as read from the buds.
public struct ExtraReading: Equatable, Sendable {
    public enum Value: Equatable, Sendable {
        case on, off
        /// An English name from Flycc's list (the apps localize it).
        case named(String)
        case percent(Int)
        /// A value the list has no name for.
        case raw(Int)
    }

    public let setting: ExtraSetting
    public let value: Value

    /// For tests and the diagnostics export: "on", "off", "42 %", the name, or "value 7".
    public var text: String {
        switch value {
        case .on: "On"
        case .off: "Off"
        case .named(let n): n
        case .percent(let p): "\(p) %"
        case .raw(let r): "value \(r)"
        }
    }
}

extension ExtraSetting {
    /// What the buds report, in `allCases` order; settings the model does not have are left out.
    /// `info`: the `0x2100/09` answer (starts with `09`), nil when not read yet.
    public static func read(settings raw: [UInt8], info: [UInt8]?) -> [ExtraReading] {
        // Flycc layout only: `0A …` with the pop-up flag 0 or 1 (AirReps' check before trusting the array).
        guard raw.count > 10, raw[0] == VendorSub.settings, raw[3] <= 1 else { return [] }
        let caps = Capabilities(info: info)
        return allCases.compactMap { s in
            guard raw.count > s.index, raw[s.index] != 0xFF, caps.allows(s) else { return nil }
            return s.decode(Int(raw[s.index])).map { ExtraReading(setting: s, value: $0) }
        }
    }

    func decode(_ v: Int) -> ExtraReading.Value? {
        func name(_ list: [String]) -> ExtraReading.Value { list.indices.contains(v) ? .named(list[v]) : .raw(v) }
        switch self {
        case .doubleTapLeft, .doubleTapRight: return name(Self.doubleTap)
        case .pressAndHoldLeft, .pressAndHoldRight: return name(Self.pressAndHold)
        case .tripleTapLeft, .tripleTapRight: return name(Self.tripleTap)
        case .fiveTapsLeft, .fiveTapsRight: return name(Self.fiveTaps)
        case .ancButton: return name(Self.ancButtonNames)
        case .digitalCrown: return v <= 1 ? name(Self.digitalCrownNames) : .raw(v)
        case .connectionPopup: return v == 0 ? .on : .off
        case .heySiri, .caseChime, .touchWhileWorn: return v == 1 ? .on : v == 0 ? .off : .raw(v)
        // Flycc checks "!= 0" for these two.
        case .adaptiveANC, .vividTransparency: return v != 0 ? .on : .off
        case .inEarSensitivityLeft, .inEarSensitivityRight: return v <= 100 ? .percent(v) : nil
        // Bit 4 on/off, low nibble 1 = shake to accept (else nod).
        case .headGestures: return v & 0x10 == 0 ? .off : .named(v & 0x0F == 1 ? "On, shake to accept" : "On, nod to accept")
        // 1 on, 2 off; anything else: the model has no multipoint switch.
        case .multipoint: return v == 1 ? .on : v == 2 ? .off : nil
        case .multipointSwitching: return v == 0 ? .named("Smart") : v == 1 ? .named("Normal") : nil
        }
    }

    /// Flycc's capability bits from the info answer (`09 | project | flags1 | … | flags2 at 7`).
    struct Capabilities {
        var project: UInt8?
        var flags1: UInt8?
        var flags2: UInt8?

        init(info: [UInt8]?) {
            guard let info, info.count >= 3, info[0] == VendorSub.info else { return }
            project = info[1]
            flags1 = info[2]
            // Minimal answers (no project, no flags2) carry no second flag byte worth trusting.
            if info.count > 7, info[1] != 0 || info[7] != 0 { flags2 = info[7] }
        }

        var isMax: Bool { project == 0x80 || project == 0x81 }

        func allows(_ s: ExtraSetting) -> Bool {
            switch s {
            case .digitalCrown, .ancButton: return isMax
            case .doubleTapLeft, .doubleTapRight, .pressAndHoldLeft, .pressAndHoldRight, .tripleTapLeft, .tripleTapRight,
                 .inEarSensitivityRight:
                return !isMax
            case .fiveTapsLeft, .fiveTapsRight: return !isMax && flags1.map { $0 & 0x10 != 0 } ?? true
            case .heySiri: return flags1.map { $0 & 0x01 != 0 } ?? true
            case .connectionPopup: return flags2.map { $0 & 0x10 != 0 } ?? true
            case .multipointSwitching: return flags2.map { $0 & 0x04 != 0 } ?? true
            default: return true
            }
        }
    }
}
