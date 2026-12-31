import Foundation

/// The earbuds and case a clone looks like, which picks its 3D model (docs/models.md). Raw values as in the fixture.
public enum EarbudShape: String, CaseIterable, Sendable {
    /// The "Pro 1" and "Pro 2" replicas, and earbuds whose model is not known.
    case pro2
    case pro3
    /// Without silicone tips: the models named by a bare number ("4 V3 TB").
    case open

    public init(_ model: CloneModel?) {
        guard let name = model?.name else { self = .pro2; return }
        self = name.first?.isNumber == true ? .open : name.hasPrefix("Pro 3") ? .pro3 : .pro2
    }
}

/// Clone models as the AirReps community lists them (airpodsreplicas.com, docs/protocol.md → "Chip landscape of the
/// clones"): which model versions use which chip and which features the community reports for them. Shown so the user
/// can name their model in the diagnostics report; the expected features say what the function test should find.
/// Community data, not checked by FlyEQ: it never unlocks a command (that is decided by the chip read from the buds).
/// Same table as `CloneModels.kt`, both checked against shared/fixtures/clone-models.json.
public struct CloneModel: Identifiable, Sendable, Equatable {
    public enum Feature: String, CaseIterable, Sendable {
        case eq, customEQ, anc, touch, pressureSensitivity, headTracking, ancBalance
    }

    public let id: String
    public let name: String
    /// TigerBuilder, HR, Huilian, Jenny; the chip maker when the builder is unknown (BES).
    public let builder: String
    /// Chip name prefixes as the buds report them (NVKEY 0x1002), e.g. "AB1562AE". Empty for non-Airoha chips.
    public let chips: [String]
    /// The app the community uses for them; "none" when there is none.
    public let app: String
    /// What the community reports; empty when unknown.
    public let features: [Feature]
    /// `UnknownDevice.guess` that leads to this model (earbuds without RACE).
    public let guess: String?
    /// Over-ear headphones (the "Max" replicas): one battery, no case lid.
    public let headphones: Bool
    /// SF Symbol for this kind of earbuds.
    public var symbol: String { headphones ? "headphones" : "earbuds" }
    /// What Flycc calls the factory presets on this model, by preset index (the buds only report the index and how many
    /// there are). Nil when unknown; FlyEQ then numbers them.
    public let presetNames: [String]?
    /// The further settings Flycc shows for this model (`BudsOption` names); nil = all FlyEQ knows. FlyEQ shows and
    /// writes only these, e.g. no stem or head-tracking settings on the Max V3 TB, whose bytes mean something unknown.
    public let options: [BudsOption]?
    /// The noise modes Flycc offers for this model; nil = all four. The Max V3 TB has no adaptive mode.
    public let noiseModes: [NoiseControl]?
    /// Unverified chip whose live custom EQ (`0x0E03`, RAM only) was confirmed by ear in a tester's report: custom EQs
    /// play live on it, built on the factory tunings it stores in the old layout (`0xF233` → `0xF234`). Saving goes
    /// to that layout's own slots (`OldLayoutSlots`).
    public let liveEQ: Bool
    /// Third number of the firmware version (NVKEY `0xFC06`, "V310.1.705.59" → 705): the TigerBuilder project, which
    /// tells models of one chip apart (AirReps Studio's `resolveModel`). Empty when unknown.
    public let firmwareProjects: [Int]
    /// First number of the firmware version, where the project number alone is ambiguous: 152.6.230.x is the Max V3P
    /// (H230), 130.6.230.x are small earbuds (S230, AirReps Studio). Nil when it doesn't matter.
    public let firmwareMajor: Int?
    /// Byte 1 of the `0x2100/09` info answer, Flycc's project id (0x81 = the two-mic Max, H25). Empty when unknown.
    public let deviceProjects: [UInt8]
    /// How the Bluetooth name of earbuds without RACE starts when it gives the model away. Empty when unknown.
    public let bluetoothNames: [String]

    public init(id: String, name: String, builder: String, chips: [String], app: String, features: [Feature],
                guess: String? = nil, headphones: Bool = false, presetNames: [String]? = nil,
                options: [BudsOption]? = nil, noiseModes: [NoiseControl]? = nil, liveEQ: Bool = false,
                firmwareProjects: [Int] = [], firmwareMajor: Int? = nil, deviceProjects: [UInt8] = [], bluetoothNames: [String] = []) {
        self.id = id
        self.name = name
        self.builder = builder
        self.chips = chips
        self.app = app
        self.features = features
        self.guess = guess
        self.headphones = headphones
        self.presetNames = presetNames
        self.options = options
        self.noiseModes = noiseModes
        self.liveEQ = liveEQ
        self.firmwareProjects = firmwareProjects
        self.firmwareMajor = firmwareMajor
        self.deviceProjects = deviceProjects
        self.bluetoothNames = bluetoothNames
    }
}

public enum CloneModels {
    /// Report value when the user does not know their model.
    public static let unknown = "unknown"

    public static let all: [CloneModel] = [
        .init(id: "tb-pro3-v7", name: "Pro 3 V7 TB", builder: "TigerBuilder", chips: ["AB1571AM"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance], firmwareProjects: [865]),
        .init(id: "tb-pro2-v5.3", name: "Pro 2 V5.3 TB", builder: "TigerBuilder", chips: ["AB1571AM"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance], firmwareProjects: [705]),
        .init(id: "tb-4-v3", name: "4 V3 TB", builder: "TigerBuilder", chips: ["AB1571AM"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance], firmwareProjects: [605]),
        .init(id: "tb-pro2-v5.2", name: "Pro 2 V5.2 TB", builder: "TigerBuilder", chips: ["AB1562AE", "AB1562E", "AB1562F"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance], firmwareProjects: [505, 52]),
        .init(id: "tb-max-v3", name: "Max V3 TB", builder: "TigerBuilder", chips: ["AB1562AE", "AB1562E"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance], headphones: true,
              presetNames: ["Z EQ", "Ultra Bass", "Pure Voice"],
              options: [.wearDetection, .ancFilter, .gameMode, .windNoise, .windSensitivity, .endCall],
              noiseModes: [.off, .anc, .transparency], liveEQ: true,
              firmwareProjects: [25], deviceProjects: [0x81]),
        .init(id: "tb-pro1-v4.9", name: "Pro 1 V4.9", builder: "TigerBuilder", chips: ["AB1562AE"], app: "FlyCC",
              features: [.eq, .customEQ, .anc, .touch, .pressureSensitivity, .headTracking, .ancBalance]),
        .init(id: "tb-pro3-v6", name: "Pro 3 V6 TB", builder: "TigerBuilder", chips: ["AB1563E", "AB1562E"], app: "FlyCC",
              features: [.eq, .touch], firmwareProjects: [82]),
        .init(id: "tb-4-v2", name: "4 V2 TB", builder: "TigerBuilder", chips: ["AB1563E", "AB1562E"], app: "FlyCC",
              features: [.eq, .touch], firmwareProjects: [62, 65]),
        .init(id: "tb-2-v3e", name: "2 V3E", builder: "TigerBuilder", chips: ["AB1563E", "AB1562E"], app: "FlyCC",
              features: [.eq, .touch], firmwareProjects: [235]),
        .init(id: "tb-max-v3p", name: "Max V3P", builder: "TigerBuilder", chips: ["AB1561M", "AB1562F"], app: "FlyCC",
              features: [], headphones: true, firmwareProjects: [230], firmwareMajor: 152),
        .init(id: "tb-max-v2-metal", name: "Max V2 Metal", builder: "TigerBuilder", chips: ["AB1561M", "AB1562F"], app: "FlyCC",
              features: [], headphones: true),
        .init(id: "hr-pro2-v5.3", name: "Pro 2 V5.3 HR", builder: "HR", chips: ["AB1562AE", "AB1562E"], app: "BullSuper",
              features: []),
        .init(id: "hr-pro2-v5.2", name: "Pro 2 V5.2 HR", builder: "HR", chips: ["AB1562AE", "AB1562E"], app: "BullSuper",
              features: []),
        .init(id: "huilian-pro3-v7", name: "Pro 3 V7 Huilian (377H3)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        .init(id: "huilian-pro3-v6", name: "Pro 3 V6 Huilian (247)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        .init(id: "huilian-pro2-v5.4", name: "Pro 2 V5.4 Huilian (377)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        .init(id: "huilian-pro2-v5.3", name: "Pro 2 V5.3 Huilian (277 Pro Max)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        .init(id: "huilian-4-v2", name: "4 V2 Huilian (247)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        .init(id: "huilian-3-v1.2", name: "3 V1.2 Huilian (A10)", builder: "Huilian", chips: [], app: "StarFun",
              features: [], guess: "huilian"),
        // XiaoBai chip, sold only by Jenny, no companion app (AirReps); recognised by its own GATT service (issue #6).
        .init(id: "jenny-pro3-se", name: "Pro 3 SE (XiaoBai)", builder: "Jenny", chips: [], app: "none",
              features: [], guess: "xiaobai"),
        // Not in the AirReps table: the earbuds of issue #13, "BES" on the box, recognised by their Bluetooth name.
        // `BES2600` is the name FlyEQ gives the chip (`BESControl`); the earbuds report none.
        .init(id: "bes-pro2-cs", name: "Pro 2 BES2600 (CsPro2 Hyb)", builder: "BES", chips: ["BES2600"], app: "HBluetooth",
              features: [.eq, .customEQ, .headTracking], guess: "bes", options: [.wearDetection, .gameMode],
              noiseModes: [.off, .anc, .transparency], bluetoothNames: ["CsPro2"]),
    ]

    /// Models that use the chip the buds reported (e.g. "AB1562AE_Earbuds"), in table order.
    public static func candidates(chipName: String?) -> [CloneModel] {
        guard let short = chipName?.split(separator: "_").first.map({ $0.uppercased() }), !short.isEmpty else { return [] }
        return all.filter { m in m.chips.contains { short.hasPrefix($0) } }
    }

    /// Models for earbuds without RACE, from the detection guess (e.g. "huilian").
    public static func candidates(guess: String?) -> [CloneModel] {
        guard let guess else { return [] }
        return all.filter { $0.guess == guess }
    }

    public static func model(id: String?) -> CloneModel? { all.first { $0.id == id } }

    /// The model the buds give away themselves, among the chip's candidates: Flycc's project id in the info answer
    /// first, else the project number in the firmware version. Nil unless exactly one model fits; the user's own pick
    /// always wins. Read data only, it unlocks nothing a picked model would not.
    public static func detect(chipName: String?, firmware: String?, info: [UInt8]?) -> CloneModel? {
        let candidates = candidates(chipName: chipName)
        if let info, info.count > 1, info[0] == VendorSub.info {
            let fits = candidates.filter { $0.deviceProjects.contains(info[1]) }
            if fits.count == 1 { return fits[0] }
        }
        guard let version = firmwareVersion(firmware) else { return nil }
        let fits = candidates.filter {
            $0.firmwareProjects.contains(version.project) && ($0.firmwareMajor ?? version.major) == version.major
        }
        return fits.count == 1 ? fits[0] : nil
    }

    /// The model of earbuds without RACE, from the Bluetooth name. Other earbuds with the same chip get none.
    public static func detect(_ device: UnknownDevice) -> CloneModel? {
        guard let name = device.name?.lowercased(), !device.race else { return nil }
        return all.first { m in
            (device.guess == nil || device.guess == m.guess) && m.bluetoothNames.contains { name.hasPrefix($0.lowercased()) }
        }
    }

    /// "V310.1.705.59" → major 310, project 705: the first and third of four dotted numbers.
    static func firmwareVersion(_ firmware: String?) -> (major: Int, project: Int)? {
        guard let firmware, let m = firmware.firstMatch(of: /V?(\d+)\.(\d+)\.(\d+)\.(\d+)/) else { return nil }
        guard let major = Int(m.output.1), let project = Int(m.output.3) else { return nil }
        return (major, project)
    }

    /// Key under which the app keeps the user's choice: the chip family ("AB1562AE" from "AB1562AE_Earbuds").
    public static func key(chipName: String?) -> String? {
        guard let short = chipName?.split(separator: "_").first.map({ $0.uppercased() }), !short.isEmpty else { return nil }
        return short
    }

    /// What goes into the diagnostics report for the user's choice (an id from the table or `unknown`).
    public static func report(id: String) -> ModelReport {
        guard let m = model(id: id) else { return ModelReport(id: unknown) }
        return ModelReport(id: m.id, name: m.name, builder: m.builder,
                           expected: m.features.isEmpty ? nil : m.features.map(\.rawValue))
    }
}

/// The model the user picked in the app (community table), with the features the community expects for it.
public struct ModelReport: Codable, Sendable, Equatable {
    public var id: String
    public var name: String?
    public var builder: String?
    public var expected: [String]?

    public init(id: String, name: String? = nil, builder: String? = nil, expected: [String]? = nil) {
        self.id = id
        self.name = name
        self.builder = builder
        self.expected = expected
    }
}
