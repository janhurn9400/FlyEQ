import Foundation

/// Earbuds without the Airoha RACE channel (e.g. other chips in AirPods clones): what the system tells about them,
/// collected read only, so support for them can be judged later. Holds no commands. Part of the diagnostics JSON
/// (`unknownDevices`), same shape on every platform (Android mirror: `UnknownDevices.kt`).
public struct UnknownDevicesReport: Codable, Sendable, Equatable {
    /// How the devices were found: `connected` (connected to the system), `scan` (advertising nearby, picked by the
    /// user), `bonded` (Android: paired or connected audio devices).
    public var methods: [String]
    public var devices: [UnknownDevice]
    /// Optional, typed by the user: model name, where bought.
    public var earbuds: String?

    public init(methods: [String], devices: [UnknownDevice], earbuds: String? = nil) {
        self.methods = methods
        self.devices = devices
        self.earbuds = earbuds
    }
}

/// One device. Android fills `deviceClass`, `type` and `uuids` (SDP cache); iOS/macOS fill `services` (GATT),
/// `deviceInfo` and, for scanned devices, the advertisement fields. No addresses or identifiers.
public struct UnknownDevice: Codable, Sendable, Equatable {
    public var name: String?
    /// `connected`, `scan` or `bonded`.
    public var source: String
    /// Connected for audio right now (Android) or connected to the system (Apple).
    public var connected: Bool?
    /// The device offers the Airoha RACE service (GATT) or SPP UUID.
    public var race: Bool
    /// Android: Bluetooth class of device as hex, e.g. `0x240404`.
    public var deviceClass: String?
    /// Android: `classic`, `le`, `dual` or `unknown`.
    public var type: String?
    /// Android: SDP UUIDs from the system cache. Apple: service UUIDs in the advertisement.
    public var uuids: [String]?
    /// Apple: GATT services with their characteristics (discovered, never read except Device Information).
    public var services: [GATTService]?
    /// Apple: Device Information Service strings (manufacturer, model, firmware …) and PnP ID (hex).
    public var deviceInfo: [String: String]?
    /// Apple scan: manufacturer data from the advertisement (hex; the first two bytes are the company ID, LE).
    public var manufacturerData: String?
    public var rssi: Int?
    /// What went wrong while inspecting it (connect refused, timeout).
    public var error: String?
    /// Chip family guessed without sending anything, e.g. `huilian` (Android).
    public var guess: String?
    /// Harmless read test (Huilian `C0` reads, Android): command → answer hex, or "keine Antwort".
    public var probe: [String: String]?

    public init(name: String?, source: String, connected: Bool? = nil, race: Bool = false, deviceClass: String? = nil,
                type: String? = nil, uuids: [String]? = nil, services: [GATTService]? = nil,
                deviceInfo: [String: String]? = nil, manufacturerData: String? = nil, rssi: Int? = nil,
                error: String? = nil) {
        self.name = name
        self.source = source
        self.connected = connected
        self.race = race
        self.deviceClass = deviceClass
        self.type = type
        self.uuids = uuids
        self.services = services
        self.deviceInfo = deviceInfo
        self.manufacturerData = manufacturerData
        self.rssi = rssi
        self.error = error
    }

    /// The Airoha RACE GATT service and the Airoha SPP UUID, normalized.
    public static let raceUUIDs: Set<String> = [
        normalizedUUID("5052494D-2DAB-0341-6972-6F6861424C45"),
        normalizedUUID("00000000-0000-0000-0099-AABBCCDDEEFF"),
    ]

    /// GATT service of the StarFun SDK (Huilian earbuds, "Buds → App"), from the StarFun APK. Specific to it, unlike the
    /// generic `FFF0` service next to it. See docs/protocol.md → "StarFun APK".
    public static let starFunService = "fff00000-e8a5-bfe5-ae89-e7bb85e8819a"

    /// Chip family guessed from GATT services or advertised UUIDs, without sending anything: `huilian` or nil.
    /// Own service of the XiaoBai earbuds (Jenny Pro 3 SE, issue #6): no RACE, no companion app, not supported.
    public static let xiaoBaiService = "4715650b-5e9d-4ac2-b898-a4fc0aa5df78"

    public static func gattGuess(services: [GATTService]?, uuids: [String]? = nil) -> String? {
        let all = Set(((services ?? []).map(\.uuid) + (uuids ?? [])).map(normalizedUUID))
        if all.contains(starFunService) { return "huilian" }
        if all.contains(xiaoBaiService) { return "xiaobai" }
        return nil
    }

    /// Lowercase 128-bit form; 16- and 32-bit short forms are expanded with the Bluetooth base UUID.
    public static func normalizedUUID(_ s: String) -> String {
        let lower = s.lowercased()
        switch lower.count {
        case 4: return "0000\(lower)-0000-1000-8000-00805f9b34fb"
        case 8: return "\(lower)-0000-1000-8000-00805f9b34fb"
        default: return lower
        }
    }
}

public struct GATTService: Codable, Sendable, Equatable {
    public var uuid: String
    public var primary: Bool
    public var characteristics: [GATTCharacteristic]

    public init(uuid: String, primary: Bool, characteristics: [GATTCharacteristic]) {
        self.uuid = uuid
        self.primary = primary
        self.characteristics = characteristics
    }
}

public struct GATTCharacteristic: Codable, Sendable, Equatable {
    public var uuid: String
    /// Property names, e.g. `read`, `write`, `writeWithoutResponse`, `notify`.
    public var properties: [String]

    public init(uuid: String, properties: [String]) {
        self.uuid = uuid
        self.properties = properties
    }

    /// Names for the GATT characteristic property bits (Core Spec Vol 3 Part G 3.3.1.1, plus CoreBluetooth's
    /// encryption-required flags), in bit order.
    public static func propertyNames(_ raw: UInt) -> [String] {
        let names: [(UInt, String)] = [
            (0x01, "broadcast"), (0x02, "read"), (0x04, "writeWithoutResponse"), (0x08, "write"),
            (0x10, "notify"), (0x20, "indicate"), (0x40, "authenticatedSignedWrites"), (0x80, "extendedProperties"),
            (0x100, "notifyEncryptionRequired"), (0x200, "indicateEncryptionRequired"),
        ]
        return names.filter { raw & $0.0 != 0 }.map(\.1)
    }
}
