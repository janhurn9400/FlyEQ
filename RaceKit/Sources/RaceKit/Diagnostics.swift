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
    public var log: [String] = []
    /// Results of the guided function test, when the user ran it.
    public var functionTest: FunctionTestReport?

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

    /// File name like `FlyEQ-Diagnose-AB1571AM-2026-12-04.json`.
    public var fileName: String {
        let chipPart = chip.map { String($0.split(separator: "_").first ?? Substring($0)) } ?? "unbekannt"
        let day = created.formatted(.iso8601.year().month().day())
        return "FlyEQ-Diagnose-\(chipPart)-\(day).json"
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
