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
    static let group = "group.io.github.flyeq.FlyEQ"
    private static let key = "liveEQ.state"
    private static let savedKey = "liveEQ.savedAt"

    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }

    static func load() -> LiveEQState? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LiveEQState.self, from: data)
    }

    static func save(_ state: LiveEQState) {
        guard let defaults, let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key)
        defaults.set(Date(), forKey: savedKey)
    }

    /// When the app last wrote a state (battery is only as fresh as the app's last contact with the buds).
    static func savedAt() -> Date? { defaults?.object(forKey: savedKey) as? Date }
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
