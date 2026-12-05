#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

// Shared by the app and the widget extension (Live Activity, Dynamic Island, home and lock screen widgets).
// The extension never talks to the buds: its buttons run `LiveActivityIntent`s, which iOS performs in the app's
// process, where `AppModel` sends the curve through the usual allowlisted path.

/// One custom EQ as the widgets show it.
struct LiveEQItem: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
}

/// What the Live Activity and the widgets show. Kept small: ActivityKit allows about 4 KB per update.
struct LiveEQState: Codable, Hashable, Sendable {
    /// At most `maxItems` custom EQs, a window around the active one.
    var items: [LiveEQItem] = []
    /// All custom EQs the user has; more than `items` means the arrows step through the rest.
    var total = 0
    var activeID: String?
    var activeName: String?
    /// Response of the active custom EQ in dB, `curvePoints` values from 20 Hz to 20 kHz (log spaced).
    var curve: [Float] = []
    var connected = false
    var deviceName: String?
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var charging = false

    static let maxItems = 4
    static let curvePoints = 64

    /// Position of the active EQ among all of the user's EQs (for "2/5").
    var activeIndexInAll: Int?

    var activeIndex: Int? { items.firstIndex { $0.id == activeID } }
}

struct FlyEQActivityAttributes: ActivityAttributes {
    typealias ContentState = LiveEQState
}

/// Latest state for the home and lock screen widgets, in the shared App Group. Without the group (some
/// re-signing services drop it) the widgets just show a placeholder that opens the app.
enum LiveEQStore {
    /// The group this project registers. Signing services with their own certificate cannot add it, but they
    /// often give the app the App Groups of their own profile instead.
    static let preferredGroup = "group.io.github.janhurn9400.FlyEQ"
    /// Keys carry the app's name: a group handed out by a signing service may be shared with other apps.
    private static let key = "io.github.flyeq.liveEQ.state"
    private static let savedKey = "io.github.flyeq.liveEQ.savedAt"

    /// Every App Group this process can use: our own group, and the groups a signing service put into the
    /// signature or profile instead. App and widget extension may not see the same list (a signing service can
    /// sign them differently), so the app writes to all of them and the widget reads the newest copy.
    static let groups: [String] = {
        let fm = FileManager.default
        let candidates = [preferredGroup] + Set(signatureGroups() + profileGroups()).subtracting([preferredGroup]).sorted()
        return candidates.filter { fm.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }()

    /// The first usable group, nil when there is none (widgets cannot get any data then).
    static var group: String? { groups.first }

    private static var allDefaults: [UserDefaults] { groups.compactMap { UserDefaults(suiteName: $0) } }

    private static let groupsKey = "com.apple.security.application-groups"

    /// App Groups listed in this bundle's `embedded.mobileprovision` (the CMS envelope holds a plain XML plist).
    /// Some signing services put no profile into app extensions.
    private static func profileGroups() -> [String] {
        let url = Bundle.main.bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return xmlPlists(in: data).compactMap { ($0["Entitlements"] as? [String: Any])?[groupsKey] as? [String] }.first ?? []
    }

    /// App Groups in the entitlements of this bundle's own code signature (an XML plist inside the executable).
    private static func signatureGroups() -> [String] {
        guard let url = Bundle.main.executableURL,
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return [] }
        return xmlPlists(in: data).compactMap { $0[groupsKey] as? [String] }.first ?? []
    }

    /// Every XML property list embedded in `data`.
    private static func xmlPlists(in data: Data) -> [[String: Any]] {
        let open = Data("<?xml".utf8), close = Data("</plist>".utf8)
        var result: [[String: Any]] = []
        var from = data.startIndex
        while let start = data.range(of: open, in: from..<data.endIndex),
              let end = data.range(of: close, in: start.upperBound..<data.endIndex) {
            if let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any] {
                result.append(plist)
            }
            from = end.upperBound
        }
        return result
    }

    /// The defaults holding the newest state among all groups.
    private static var newest: UserDefaults? {
        allDefaults.filter { $0.data(forKey: key) != nil }
            .max { ($0.object(forKey: savedKey) as? Date ?? .distantPast) < ($1.object(forKey: savedKey) as? Date ?? .distantPast) }
    }

    static func load() -> LiveEQState? {
        guard let data = newest?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LiveEQState.self, from: data)
    }

    static func save(_ state: LiveEQState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        let now = Date()
        for defaults in allDefaults {
            defaults.set(data, forKey: key)
            defaults.set(now, forKey: savedKey)
        }
    }

    /// When the app last wrote a state (battery is only as fresh as the app's last contact with the buds).
    static func savedAt() -> Date? { newest?.object(forKey: savedKey) as? Date }
}

// MARK: - Intents (performed in the app)

enum LiveEQCommand: Sendable {
    case select(String)
    case step(Int)
}

/// Set by the app at launch; nil in the widget extension, which never performs these intents itself.
@MainActor
enum LiveEQBridge {
    static var handler: ((LiveEQCommand) async -> Void)?

    static func perform(_ command: LiveEQCommand) async {
        await handler?(command)
    }
}

struct SelectEQIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "EQ wählen"
    static let isDiscoverable = false

    @Parameter(title: "EQ") var eqID: String

    init() {}
    init(eqID: String) { self.eqID = eqID }

    func perform() async throws -> some IntentResult {
        await LiveEQBridge.perform(.select(eqID))
        return .result()
    }
}

struct StepEQIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Nächster EQ"
    static let isDiscoverable = false

    @Parameter(title: "Richtung") var offset: Int

    init() {}
    init(offset: Int) { self.offset = offset }

    func perform() async throws -> some IntentResult {
        await LiveEQBridge.perform(.step(offset))
        return .result()
    }
}
#endif
