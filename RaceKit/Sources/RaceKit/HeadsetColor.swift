import Foundation

/// The colour over-ear headphones are set to: setting 27 of the Flycc settings array (NVKEY `0xFC05`),
/// The numbers and their order come from the firmware of a Max V3 TB (H25): 0–4 the first model's colours, 5–9 the
/// USB-C ones. Blue and starlight are verified on real headphones (docs/protocol.md). The maker may have set another
/// colour than the headphones have.
public enum HeadsetColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case spaceGray, silver, green, skyBlue, pink
    case midnight, starlight, blue, orange, purple

    public static let setting = 27
    /// The colours that name the USB-C model.
    public static let usbC: [HeadsetColor] = [.midnight, .starlight, .blue, .orange, .purple]
    public var id: String { rawValue }
    public var isUSBC: Bool { Self.usbC.contains(self) }
    public var value: UInt8 { UInt8(Self.allCases.firstIndex(of: self)!) }

    /// The colour can be written: Max V3 TB with the ten colours, and only from one USB-C colour to another. Changing
    /// to or from the first model's colours makes the firmware do something more, which was never tried.
    public static func canChange(settings raw: [UInt8], info: [UInt8]?) -> Bool {
        guard let info, info.count > 7, info[1] == 0x81, info[7] & 0x40 != 0 else { return false }
        return HeadsetColor(settings: raw, info: info)?.isUSBC == true
    }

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
