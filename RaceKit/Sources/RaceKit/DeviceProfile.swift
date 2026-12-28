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
    /// The model the earbuds gave away themselves (`CloneModels.detect`), for their controls offline.
    public var detectedModel: String?
    public var lastSeen: Date?
    /// `HeadsetColor` the user picked for the picture in the app, and the one the headphones reported.
    public var color: String?
    public var reportedColor: String?
    /// What the headphones reported before the user first wrote another colour to them.
    public var originalColor: String?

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
        detectedModel = try c.decodeIfPresent(String.self, forKey: .detectedModel)
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        reportedColor = try c.decodeIfPresent(String.self, forKey: .reportedColor)
        originalColor = try c.decodeIfPresent(String.self, forKey: .originalColor)
    }
}

/// Which profile connected earbuds belong to.
public enum ProfileMatch: Equatable, Sendable {
    /// Seen before with this link: that profile.
    case known(UUID)
    /// The profile made from older data that no earbuds have claimed yet, and these earbuds have its chip.
    case adopt(UUID)
    /// Maybe that profile's earbuds over another way (the Mac reaches the same buds over GATT and RFCOMM with
    /// different ids): same chip and Bluetooth name, and the profile has no id of this kind yet. Two identical pairs
    /// look the same, so the user is asked once.
    case ask(UUID)
    /// New earbuds: a profile of their own.
    case new

    /// Profiles new earbuds may be assigned to ("Already Added", e.g. after the phone forgot them), best guess first.
    /// Only profiles of the same chip, and of the same model when both are known: a Max profile never goes onto
    /// in-ears. `models`: the model known per profile (picked or given away by the earbuds). A profile whose chip was
    /// never read fits only earbuds whose chip cannot be read either.
    public static func candidates(name: String, chip: String?, model: String?, in profiles: [DeviceProfile],
                                  models: [UUID: String] = [:]) -> [DeviceProfile] {
        let fitting = profiles.filter { p in
            guard p.chip == chip else { return false }
            if let model, let pm = models[p.id], pm != model { return false }
            return true
        }
        func score(_ p: DeviceProfile) -> Int {
            (p.bluetoothName == name ? 2 : 0) + (model != nil && models[p.id] == model ? 1 : 0)
        }
        // Stable: equal scores keep the list's order.
        return fitting.enumerated().sorted { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }.map(\.element)
    }

    /// The kind of a link id ("ble", "bt"): ids of one kind identify one physical pair on this device.
    static func kind(_ linkID: String) -> Substring { linkID.prefix { $0 != ":" } }

    /// `linkID`: the link's identifier; `name`: Bluetooth name; `chip`: chip name read from the buds (nil if unknown).
    public static func find(linkID: String, name: String, chip: String?, in profiles: [DeviceProfile]) -> ProfileMatch {
        if let p = profiles.first(where: { $0.linkIDs.contains(linkID) }) { return .known(p.id) }
        // Older data goes to the earbuds it was made with: same chip, or any when it never saw one.
        if let p = profiles.first(where: { $0.isUnclaimed && ($0.chip == nil || $0.chip == chip) }) { return .adopt(p.id) }
        // A profile that already knows an id of this kind belongs to other earbuds (an identical second pair).
        let kind = Self.kind(linkID)
        if let chip, let p = profiles.first(where: { p in
            p.chip == chip && p.bluetoothName == name && !p.linkIDs.contains { Self.kind($0) == kind }
        }) { return .ask(p.id) }
        return .new
    }
}
