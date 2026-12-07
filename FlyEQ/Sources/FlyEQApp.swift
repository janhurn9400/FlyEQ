import RaceKit
import SwiftUI

@main
struct FlyEQApp: App {
    @State private var model: AppModel
    #if os(macOS)
    @State private var menuBar: MenuBarController
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    #endif

    init() {
        let model = AppModel()
        model.start()
        _model = State(initialValue: model)
        #if os(macOS)
        _menuBar = State(initialValue: MenuBarController(model: model))
        #endif
        #if os(iOS)
        // Dynamic Island / widgets: mirrors battery and EQ, and performs their buttons.
        LiveEQController.shared.attach(model)
        // Segmented controls (noise control): the selected icon takes the accent colour, the others stay neutral.
        let segmented = UISegmentedControl.appearance()
        segmented.setTitleTextAttributes([.foregroundColor: UIColor(AppColor.accent)], for: .selected)
        segmented.setTitleTextAttributes([.foregroundColor: UIColor.secondaryLabel], for: .normal)
        if #unavailable(iOS 26) {
            // iOS 18: the tab bar turns transparent at the end of a list, so on the aura the selected tab vanishes.
            // Keep the blurred bar throughout, as the glass bar does on iOS 26.
            let tabBar = UITabBarAppearance()
            tabBar.configureWithDefaultBackground()
            UITabBar.appearance().scrollEdgeAppearance = tabBar
        }
        #endif
    }

    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppearanceMode.key) private var appearance: AppearanceMode = .system
    #endif

    var body: some Scene {
        #if os(macOS)
        // The menu bar item is AppKit (status item + popover, see MenuBarController); a scene is still required.
        Settings { EmptyView() }
        #else
        WindowGroup {
            HomeView()
                #if DEBUG
                .overlay { if ProcessInfo.processInfo.arguments.contains("-showHearLens") { HearLensDemo() } }
                #endif
                .environment(model)
                .onOpenURL { model.open($0) }
                .tint(AppColor.accent)
                .preferredColorScheme(appearance.scheme)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    model.setVisible(phase == .active)
                    if phase != .active { model.batteryLog.save() }
                    if phase == .active { LiveEQController.shared.appBecameActive() }
                }
        }
        #endif
    }
}

#if os(macOS)
/// Receives `flyeq://` links and `.flyeq` files (the app has no window scene for `onOpenURL`).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            let raw = UserDefaults.standard.string(forKey: AppearanceMode.key) ?? ""
            (AppearanceMode(rawValue: raw) ?? .system).apply()
            AppUpdates.shared.start()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { MenuBarController.shared?.handleOpen(urls) }
    }
}
#endif
