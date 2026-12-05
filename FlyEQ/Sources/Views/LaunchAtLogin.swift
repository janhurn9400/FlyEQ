#if os(macOS)
import ServiceManagement
import SwiftUI

/// "Open at login" for the menu bar app, via the system's login items (SMAppService). The switch shows what the
/// system has registered, so it stays right when the user changes it in System Settings.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Open at login")
                Spacer()
                Toggle("Open at login", isOn: Binding(get: { status == .enabled || status == .requiresApproval },
                                                              set: set))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            if status == .requiresApproval {
                HStack(spacing: 6) {
                    Text("Please allow it in System Settings under Login Items.")
                    Button("Open") { SMAppService.openSystemSettingsLoginItems() }
                        .buttonStyle(.link)
                }
                .font(.app(.footnote))
                .foregroundStyle(AppColor.warn)
            } else if failed {
                Text("Could not be changed. Is FlyEQ in the Applications folder?")
                    .font(.app(.footnote))
                    .foregroundStyle(AppColor.warn)
            }
        }
        .onAppear { status = SMAppService.mainApp.status }
        // The user may change it in System Settings meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failed = false
        } catch {
            failed = true
        }
        status = SMAppService.mainApp.status
    }
}
#endif
