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

/// Press sensitivity of one stem (50–100 %, 75 is the factory default). Written when the slider is released.
struct PressSensitivitySlider: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    @State private var dragging: Double?

    private var stored: Double? { model.session.settings?.value(option).map(Double.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                OptionLabel(option: option, showsDetail: false)
                Spacer(minLength: 12)
                if let v = dragging ?? stored {
                    Text("\(Int(v)) %")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Button("Standard") { model.setOption(option, BudsOption.pressSensitivityDefault) }
                    .buttonStyle(.borderless)
                    .disabled(!model.optionWritable(option) || stored == Double(BudsOption.pressSensitivityDefault))
            }
            Slider(value: Binding(get: { dragging ?? stored ?? Double(BudsOption.pressSensitivityDefault) },
                                  set: { dragging = $0 }),
                   in: Double(BudsOption.pressSensitivityRange.lowerBound)...Double(BudsOption.pressSensitivityRange.upperBound),
                   step: 5) { editing in
                guard !editing, let v = dragging else { return }
                model.setOption(option, UInt8(v))
                dragging = nil
            }
            .disabled(!model.optionWritable(option) || stored == nil)
        }
        .help(L(option.detail))
    }
}

/// Press speed and press-and-hold duration: two pickers that share one settings byte (`0x13`).
struct PressTimingPickers: View {
    @Environment(AppModel.self) private var model
    private let option = BudsOption.pressTiming
    private static let speeds = ["Standard", "Langsamer", "Am langsamsten"]
    private static let holds = ["Standard", "Kürzer", "Am kürzesten"]

    private var raw: UInt8? { model.session.settings?.value(option) }

    var body: some View {
        row("Drückgeschwindigkeit", Self.speeds, get: { $0 & 0x0F }) { BudsOption.pressTiming(speed: $1, longPress: $0 >> 4) }
        row("Dauer für langes Drücken", Self.holds, get: { $0 >> 4 }) { BudsOption.pressTiming(speed: $0 & 0x0F, longPress: $1) }
    }

    private func row(_ title: LocalizedStringKey, _ names: [String], get: @escaping (UInt8) -> UInt8,
                     compose: @escaping (UInt8, UInt8) -> UInt8) -> some View {
        Picker(selection: Binding<UInt8?>(
            get: { raw.map(get) },
            set: { if let v = $0, let raw { model.setOption(option, compose(raw, v)) } })) {
            ForEach(names.indices, id: \.self) { i in Text(L(names[i])).tag(Optional(UInt8(i))) }
        } label: {
            Text(title)
        }
        .pickerStyle(.menu)
        #if os(macOS)
        .controlSize(.small)
        #endif
        .disabled(!model.optionWritable(option) || raw.map { BudsOption.pressTiming.choices.map(\.value).contains($0) } != true)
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

    /// "0.5.0 (13)": version and build from the bundle.
    static let appVersion: String = {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "–"
        return (info?["CFBundleVersion"] as? String).map { "\(v) (\($0))" } ?? v
    }()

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
                OptionPicker(option: .windSensitivity)
            }
            .auraRows()
            Section {
                PressSensitivitySlider(option: .pressSensitivityLeft)
                PressSensitivitySlider(option: .pressSensitivityRight)
                PressTimingPickers()
                OptionPicker(option: .endCall)
            } header: {
                Text("Bedienung")
            } footer: {
                Text("Gilt für das Drücken am Stiel. Was ein Druck auslöst, stellst du in den Bluetooth-Einstellungen des Geräts ein.")
            }
            .auraRows()
            Section("Räumliches Audio") {
                OptionPicker(option: .headTracking)
            }
            .auraRows()
            AppearanceSection()
                .auraRows()
            TransferSection()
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
                LabeledContent("App-Version", value: Self.appVersion)
                if model.isReady, model.session.writeAccess != .verified,
                   let key = CloneModels.key(chipName: model.session.chip?.name) {
                    ModelPicker(key: key, candidates: CloneModels.candidates(chipName: model.session.chip?.name))
                }
                DiagnosticsExportRow()
                if !model.isReady {
                    UnknownDevicesButton(prominent: false)
                }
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
