import Foundation

/// The colour over-ear headphones are set to: setting 27 of the Flycc settings array (NVKEY `0xFC05`), read only here.
/// The numbers and their order come from the firmware of a Max V3 TB (H25): 0–4 the first model's colours, 5–9 the
/// USB-C ones. Blue and starlight are verified on real headphones (docs/protocol.md). The maker may have set another
/// colour than the headphones have.
public enum HeadsetColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case spaceGray, silver, green, skyBlue, pink
    case midnight, starlight, blue, orange, purple

    public static let setting = 27
    public var id: String { rawValue }

    /// Nil when the headphones report no colour. `info`: the `0x2100/09` answer.
    public init?(settings raw: [UInt8], info: [UInt8]?) {
        let caps = ExtraSetting.Capabilities(info: info)
        guard raw.count > Self.setting, raw[0] == VendorSub.settings, caps.isMax,
              Self.allCases.indices.contains(Int(raw[Self.setting])) else { return nil }
        let value = Int(raw[Self.setting])
        // 0 is also what an unset value looks like; it counts only where the ten colours are offered (flags2 bit 6).
        if value == 0, (caps.flags2 ?? 0) & 0x40 == 0 { return nil }
        self = Self.allCases[value]
    }
}
