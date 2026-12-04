import RaceKit
import SwiftUI

// MARK: - Single controls

/// On/off setting as a native switch, with its explanation as caption (iOS) or tooltip (macOS).
struct OptionToggle: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    var showsDetail = true

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            OptionLabel(option: option, showsDetail: showsDetail)
            Spacer(minLength: 12)
            Toggle(L(option.title), isOn: Binding(
                get: { model.session.settings?.isOn(option) ?? false },
                set: { on in
                    if let v = on ? option.onValue : option.offValue { model.setOption(option, v) }
                }))
                .labelsHidden()
                .toggleStyle(.switch)
                #if os(macOS)
                .controlSize(.small)
                #endif
                .disabled(!model.optionWritable(option) || model.session.settings?.isOn(option) == nil)
        }
        .help(L(option.detail))
    }
}

/// Setting with several values as a native pop-up menu.
struct OptionPicker: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    var showsDetail = true

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            OptionLabel(option: option, showsDetail: showsDetail)
            Spacer(minLength: 12)
            Picker(L(option.title), selection: Binding<UInt8?>(
                get: { model.session.settings?.value(option) },
                set: { if let v = $0 { model.setOption(option, v) } })) {
                ForEach(option.choices, id: \.value) { choice in
                    Text(L(choice.name)).tag(Optional(choice.value))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            #if os(macOS)
            .controlSize(.small)
            #endif
            .disabled(!model.optionWritable(option))
        }
        .help(L(option.detail))
    }
}

/// Title, optional explanation, and a lock while the command is not approved yet.
private struct OptionLabel: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    let showsDetail: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(L(option.title))
                if !OutgoingGuard.isApproved(option) {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("Noch nicht freigegeben: Der Befehl wird zuerst an den Earbuds getestet.")
                }
            }
            if showsDetail {
                Text(L(option.detail))
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Quick settings (menu / home screen)

/// Options next to noise control: the ANC filter (only while ANC is on) and Conversation Awareness.
struct NoiseOptions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.session.noiseControl == .anc {
                OptionPicker(option: .ancFilter, showsDetail: false)
            }
            OptionToggle(option: .conversationAwareness, showsDetail: false)
        }
        .animation(.smooth, value: model.session.noiseControl)
    }
}

// MARK: - Settings (rarely changed)

/// Settings window (macOS) / settings screen (iOS): options that are rarely changed, plus device info.
struct BudsSettingsView: View {
    @Environment(AppModel.self) private var model

    private var accessText: String {
        guard model.isReady else { return "–" }
        switch model.session.writeAccess {
        case .verified: return String(localized: "Getestet")
        case .experimental: return String(localized: "Experimentell")
        case .readOnly: return String(localized: "Nur lesen")
        }
    }

    var body: some View {
        Form {
            Section("Wiedergabe") {
                OptionToggle(option: .wearDetection)
                OptionToggle(option: .gameMode)
            }
            .auraRows()
            Section("Mikrofone und Geräuschunterdrückung") {
                OptionPicker(option: .ancFilter)
                OptionToggle(option: .conversationAwareness)
                OptionToggle(option: .windNoise)
            }
            .auraRows()
            Section("Räumliches Audio") {
                OptionPicker(option: .headTracking)
            }
            .auraRows()
            AppearanceSection()
                .auraRows()
            #if os(iOS)
            LiveActivitySection()
                .auraRows()
            #endif
            Section("Allgemein") {
                LanguagePicker()
                #if os(macOS)
                LaunchAtLoginToggle()
                #endif
            }
            .auraRows()
            Section {
                LabeledContent("Gerät", value: model.deviceName)
                LabeledContent("Chip", value: model.session.chip?.name ?? "–")
                LabeledContent("Firmware", value: model.session.chip?.firmware ?? "–")
                LabeledContent("Zugriff", value: accessText)
                DiagnosticsExportRow()
                if model.isReady, model.session.writeAccess != .verified {
                    FunctionTestButton(prominent: false)
                }
            } header: {
                Text("Info")
            } footer: {
                if !model.unapprovedOptions.isEmpty {
                    Label("Einstellungen mit Schloss werden angezeigt, lassen sich aber noch nicht ändern. Die Befehle werden zuerst an echten Earbuds getestet.", systemImage: "lock.fill")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Einstellungen")
        #if os(macOS)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }
}

#if os(iOS)
/// Dynamic Island: the active EQ, and buttons to switch between the user's own EQs.
private struct LiveActivitySection: View {
    @Environment(AppModel.self) private var model
    @AppStorage(LiveEQController.enabledKey) private var enabled = false

    var body: some View {
        Section {
            Toggle("In der Dynamic Island", isOn: $enabled)
                .onChange(of: enabled) { _, on in LiveEQController.shared.setEnabled(on) }
                .disabled(!LiveEQController.shared.available)
        } header: {
            Text("Live-Aktivität")
        } footer: {
            if !LiveEQController.shared.available {
                Text("Live-Aktivitäten sind für FlyEQ ausgeschaltet (Einstellungen › FlyEQ).")
            } else if model.customEQs.isEmpty {
                Text("Zeigt deinen EQ in der Dynamic Island und auf dem Sperrbildschirm. Leg zuerst einen eigenen EQ an, um dort zu wechseln.")
            } else {
                Text("Zeigt deinen EQ in der Dynamic Island und auf dem Sperrbildschirm. Tippen wechselt zwischen deinen eigenen EQs. iOS beendet sie nach 8 Stunden; beim nächsten Öffnen von FlyEQ startet sie neu.")
            }
            if LiveEQStore.group == nil {
                Label("Die Widgets brauchen eine App Group, die diese Signierung nicht enthält; sie zeigen deshalb nur „FlyEQ öffnen“. Die Dynamic Island funktioniert trotzdem.", systemImage: "exclamationmark.triangle")
            }
        }
        .font(.app(.body))
    }
}
#endif
