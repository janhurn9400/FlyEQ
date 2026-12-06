#if os(macOS)
import Sparkle
import SwiftUI

/// Mac updates via Sparkle: the feed (`SUFeedURL`, appcast.xml in the repo) lists the DMG of the latest GitHub
/// release, signed with FlyEQ's EdDSA key (`SUPublicEDKey`). Sparkle checks daily unless switched off, shows its own
/// window with the release notes, and installs through its launcher service (the app is sandboxed).
@MainActor
final class AppUpdates {
    static let shared = AppUpdates()

    let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    var updater: SPUUpdater { controller.updater }

    /// Started from the app delegate; not in demo mode, so screenshots and tests never show an update window.
    func start() {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        controller.startUpdater()
    }

    func checkNow() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

/// Settings › General: automatic update checks on/off.
struct AutomaticUpdatesToggle: View {
    @State private var on = AppUpdates.shared.updater.automaticallyChecksForUpdates

    var body: some View {
        HStack {
            Text("Check for updates automatically")
            Spacer()
            Toggle("Check for updates automatically", isOn: $on)
                .labelsHidden()
                .toggleStyle(.switch)
                .onChange(of: on) { _, value in AppUpdates.shared.updater.automaticallyChecksForUpdates = value }
        }
    }
}
#endif
