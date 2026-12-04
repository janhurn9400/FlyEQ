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
