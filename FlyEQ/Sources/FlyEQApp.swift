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
        // Segmented controls (noise control): the selected icon takes the accent colour, the others stay neutral.
        let segmented = UISegmentedControl.appearance()
        // In dark mode the selected segment is a grey pill that the accent barely stands out from: label colour there.
        let accent = UIColor(AppColor.accent)
        segmented.setTitleTextAttributes([.foregroundColor: UIColor { $0.userInterfaceStyle == .dark ? .label : accent }],
                                         for: .selected)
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
            .commands {
                // The app menu's "Settings…" (⌘,) opens FlyEQ's own settings window, not this empty scene.
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { menuBar.showSettings() }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
        #else
        WindowGroup {
            HomeView()
                .modelStage()
                #if DEBUG
                .overlay { if ProcessInfo.processInfo.arguments.contains("-showHearLens") { HearLensDemo() } }
                .overlay { if ProcessInfo.processInfo.arguments.contains("-showLimiterData") { LimiterDataDemo() } }
                .overlay { if ProcessInfo.processInfo.arguments.contains("-showRestartGuide") { RestartGuideDemo() } }
                #endif
                .environment(model)
                .onOpenURL { model.open($0) }
                .tint(AppColor.accent)
                .preferredColorScheme(appearance.scheme)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    model.setVisible(phase == .active)
                    if phase != .active { model.batteryLog.save() }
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
            DockPresence.shared.start()
        }
    }

    /// Click on the Dock icon: bring the open windows to the front.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            for window in DockPresence.windows where window.isMiniaturized { window.deminiaturize(nil) }
            DockPresence.windows.last?.makeKeyAndOrderFront(nil)
        }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { MenuBarController.shared?.handleOpen(urls) }
    }
}
/// A menu bar app has no Dock icon, so a window behind others (settings, Find My Sound, the hearing test …) was
/// hard to get back. While such a window is open FlyEQ shows in the Dock and the app switcher; with the last one
/// closed it is a menu bar item again. The menu bubble is a panel and does not count.
@MainActor
final class DockPresence {
    static let shared = DockPresence()
    private var observers: [NSObjectProtocol] = []

    /// FlyEQ's own windows that count: titled, normal level, not panels, shown or in the Dock as minimized.
    static var windows: [NSWindow] {
        NSApp.windows.filter { w in
            !(w is NSPanel) && w.styleMask.contains(.titled) && w.level == .normal && (w.isVisible || w.isMiniaturized)
        }
    }

    func start() {
        let names: [Notification.Name] = [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification,
                                          NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
                                          // Shown without becoming key (the app was not active yet).
                                          NSWindow.didChangeOcclusionStateNotification]
        observers = names.map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { _ in
                // After the close has happened: during `willClose` the window is still visible.
                DispatchQueue.main.async { MainActor.assumeIsolated { DockPresence.shared.update() } }
            }
        }
    }

    /// Brings one of FlyEQ's windows to the front. The Dock icon is switched on first, while the click that asked
    /// for the window still lets the app activate: switching it on afterwards deactivates the app, and macOS then
    /// often refuses the second activation, so the window opened behind the other apps.
    static func present(_ window: NSWindow?) {
        guard let window else { return }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // The policy change settles in the next run loop pass: ask once more then.
        DispatchQueue.main.async {
            guard !NSApp.isActive || !window.isKeyWindow else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func update() {
        let wanted: NSApplication.ActivationPolicy = Self.windows.isEmpty ? .accessory : .regular
        guard NSApp.activationPolicy() != wanted else { return }
        let key = NSApp.keyWindow
        NSApp.setActivationPolicy(wanted)
        if wanted == .regular {
            // Switching the policy can leave the app inactive: keep the window that was just opened in front.
            NSApp.activate()
            key?.makeKeyAndOrderFront(nil)
        }
    }
}
#endif

