import Foundation

/// Read-only snapshot for a bug report or for unlocking other earbuds: chip, firmware, raw answers and log.
/// Holds no RACE commands, only what the buds answered. Exported as JSON by the app.
public struct Diagnostics: Codable, Sendable {
    public var format = "flyeq-diagnose-1"
    public var created: Date
    public var chip: String?
    public var firmware: String?
    /// verified / experimental / readOnly
    public var access: String
    /// `0x2100 / 09` answer (hex).
    public var info: String?
    /// `0x2100 / 0A` settings array (hex).
    public var settings: String?
    /// NVKEY → value (hex), "leer" or "keine Antwort".
    public var nvkeys: [String: String] = [:]
    /// `0x2C83` module → answer payload (hex) or "keine Antwort".
    public var mmiConfig: [String: String] = [:]
    /// Further read-only SDK queries (`0x1E08` build info, `0x0CCF` audio link) → answer payload (hex) or "no answer".
    public var queries: [String: String]?
    public var log: [String] = []
    /// Results of the guided function test, when the user ran it.
    public var functionTest: FunctionTestReport?
    /// Where the report was made, e.g. "macOS 26.1, FlyEQ 0.5.0" (Android fills it as well).
    public var platform: String?
    /// Earbuds that do not speak RACE: what the system knows about them (read only). Set instead of the RACE fields
    /// when FlyEQ found no buds with the Airoha control channel.
    public var unknownDevices: UnknownDevicesReport?
    /// HR check (Android only: `AT+CB` on SPP 0x1101, user's tap): answer keys → values without serials.
    /// Mirror of the Kotlin field; the Apple apps never fill it (no classic SPP there).
    public var hrProbe: [String: String]?
    /// The model the user picked from the community table (`CloneModels`), or id `unknown`; nil when not asked.
    public var model: ModelReport?

    public init(created: Date, chip: String?, firmware: String?, access: String) {
        self.created = created
        self.chip = chip
        self.firmware = firmware
        self.access = access
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Report for earbuds without RACE: no chip, `access` = `noRace`, only `unknownDevices`.
    public init(unknownDevices: UnknownDevicesReport, created: Date, platform: String?) {
        self.init(created: created, chip: nil, firmware: nil, access: Self.noRaceAccess)
        self.platform = platform
        self.unknownDevices = unknownDevices
    }

    public static let noRaceAccess = "noRace"

    /// File name like `FlyEQ-Diagnostics-AB1571AM-2026-12-04.json` (`…-no-RACE-…` for unknown earbuds).
    public var fileName: String {
        let fallback = unknownDevices != nil ? "no-RACE" : "unknown"
        let chipPart = chip.map { String($0.split(separator: "_").first ?? Substring($0)) } ?? fallback
        let day = created.formatted(.iso8601.year().month().day())
        return "FlyEQ-Diagnostics-\(chipPart)-\(day).json"
    }
}

/// What the guided function test found: per step the automatic result (sent, read back, observed) and the user's
/// answer (heard / not heard). Holds no commands.
public struct FunctionTestReport: Codable, Sendable {
    public struct Step: Codable, Sendable {
        public var id: String
        public var title: String
        /// ok, notApplied, rejected, noAnswer, blocked, observed, notObserved, skipped, info
        public var result: String
        /// yes, no, unsure, or nil when not asked or not answered.
        public var answer: String?
        public var detail: String?

        public init(id: String, title: String, result: String, answer: String?, detail: String?) {
            self.id = id
            self.title = title
            self.result = result
            self.answer = answer
            self.detail = detail
        }
    }

    public var steps: [Step]
    /// Optional, typed by the user: model name, where bought.
    public var earbuds: String?
    public var comment: String?
    /// Whether everything changed during the test was set back.
    public var restored: Bool

    public init(steps: [Step], earbuds: String?, comment: String?, restored: Bool) {
        self.steps = steps
        self.earbuds = earbuds
        self.comment = comment
        self.restored = restored
    }
}
