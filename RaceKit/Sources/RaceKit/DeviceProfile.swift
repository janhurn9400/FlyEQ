import Foundation

/// One pair of earbuds the app has been connected to: its own EQs, Personal Tuning and factory tunings live under its
/// id (the app keeps them), and what it can do is remembered, so its profile can be opened and edited offline.
public struct DeviceProfile: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Shown in the profile menu; the Bluetooth name until the user renames it.
    public var name: String
    public var nameIsAuto: Bool
    /// Link identifiers this pair was seen with (`RaceLink.deviceID`): one per transport and device, kept local.
    public var linkIDs: [String]
    /// What the earbuds called themselves last time (Bluetooth name), to recognise them over another transport.
    public var bluetoothName: String?
    /// Chip name and firmware as read (NVKEY `0x1002` / `0xFC06`).
    public var chip: String?
    public var firmware: String?
    /// Factory presets the buds have (nil = all five).
    public var presetCount: Int?
    /// The buds have custom EQ slots (read on a verified chip).
    public var hasSlots: Bool
    public var lastSeen: Date?

    public init(id: UUID = UUID(), name: String, nameIsAuto: Bool = true, linkIDs: [String] = [],
                bluetoothName: String? = nil, chip: String? = nil, firmware: String? = nil,
                presetCount: Int? = nil, hasSlots: Bool = false, lastSeen: Date? = nil) {
        self.id = id
        self.name = name
        self.nameIsAuto = nameIsAuto
        self.linkIDs = linkIDs
        self.bluetoothName = bluetoothName
        self.chip = chip
        self.firmware = firmware
        self.presetCount = presetCount
        self.hasSlots = hasSlots
        self.lastSeen = lastSeen
    }

    /// Made from the data of an app version without profiles, not yet tied to earbuds: earbuds with its chip (the
    /// chip its factory tunings were read from, if any) take it over.
    public var isUnclaimed: Bool { linkIDs.isEmpty }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        nameIsAuto = try c.decodeIfPresent(Bool.self, forKey: .nameIsAuto) ?? false
        linkIDs = try c.decodeIfPresent([String].self, forKey: .linkIDs) ?? []
        bluetoothName = try c.decodeIfPresent(String.self, forKey: .bluetoothName)
        chip = try c.decodeIfPresent(String.self, forKey: .chip)
        firmware = try c.decodeIfPresent(String.self, forKey: .firmware)
        presetCount = try c.decodeIfPresent(Int.self, forKey: .presetCount)
        hasSlots = try c.decodeIfPresent(Bool.self, forKey: .hasSlots) ?? false
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen)
    }
}

/// Which profile connected earbuds belong to.
public enum ProfileMatch: Equatable, Sendable {
    /// Seen before with this link: that profile.
    case known(UUID)
    /// Not seen with this link, but recognisable: same chip and Bluetooth name (the Mac reaches the same buds over
    /// GATT and RFCOMM with different ids), or the profile made from older data that no earbuds have claimed yet.
    case adopt(UUID)
    /// New earbuds: a profile of their own.
    case new

    /// `linkID`: the link's identifier; `name`: Bluetooth name; `chip`: chip name read from the buds (nil if unknown).
    public static func find(linkID: String, name: String, chip: String?, in profiles: [DeviceProfile]) -> ProfileMatch {
        if let p = profiles.first(where: { $0.linkIDs.contains(linkID) }) { return .known(p.id) }
        if let chip, let p = profiles.first(where: { $0.chip == chip && $0.bluetoothName == name }) { return .adopt(p.id) }
        // Older data goes to the earbuds it was made with: same chip, or any when it never saw one.
        if let p = profiles.first(where: { $0.isUnclaimed && ($0.chip == nil || $0.chip == chip) }) { return .adopt(p.id) }
        return .new
    }
}
