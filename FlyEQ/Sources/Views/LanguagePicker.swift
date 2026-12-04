import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The app's language: the system's (German or, for every other system language, English), or fixed.
/// Stored as the app's own `AppleLanguages`, so it takes effect on the next launch. The Mac app restarts itself.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, de, en
    var id: String { rawValue }

    /// Names in their own language, so anyone finds theirs.
    var title: String {
        switch self {
        case .system: String(localized: "Systemsprache")
        case .de: "Deutsch"
        case .en: "English"
        }
    }

    static var current: AppLanguage {
        let stored = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] as? [String]
        return stored?.first.flatMap { AppLanguage(rawValue: String($0.prefix(2))) } ?? .system
    }

    func apply() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
        }
    }

    /// The language the app runs in right now.
    static var running: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

struct LanguagePicker: View {
    @State private var selection = AppLanguage.current
    @State private var restartNeeded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(selection: Binding(get: { selection }, set: choose)) {
                ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
            } label: {
                Label("Sprache", systemImage: "globe")
            }
            if restartNeeded {
                #if os(macOS)
                HStack(spacing: 6) {
                    Text("Wird nach einem Neustart übernommen.")
                    Button("Jetzt neu starten") { AppLanguage.relaunch() }
                        .buttonStyle(.link)
                }
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                #else
                Text("Wird übernommen, sobald du FlyEQ neu startest.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                #endif
            }
        }
    }

    private func choose(_ language: AppLanguage) {
        selection = language
        language.apply()
        let target = language == .system
            ? (Locale.preferredLanguages.first?.hasPrefix("de") == true ? "de" : "en")
            : language.rawValue
        restartNeeded = target != AppLanguage.running
    }
}

#if os(macOS)
extension AppLanguage {
    /// Starts a new instance of the app and quits this one.
    @MainActor static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
#endif
