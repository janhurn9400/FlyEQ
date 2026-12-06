import RaceKit
import SwiftUI

// MARK: - Single controls

/// On/off setting as a native switch, with its explanation as caption (iOS) or tooltip (macOS).
struct OptionToggle: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    var showsDetail = true

    private var isOn: Binding<Bool> {
        Binding(get: { model.session.settings?.isOn(option) ?? false },
                set: { on in if let v = on ? option.onValue : option.offValue { model.setOption(option, v) } })
    }

    private var disabled: Bool { !model.optionWritable(option) || model.session.settings?.isOn(option) == nil }

    var body: some View {
        #if os(iOS)
        // The system row: title and caption on the left, the switch centred on the right; the whole row is one
        // control for VoiceOver.
        Toggle(isOn: isOn) { OptionLabel(option: option, showsDetail: showsDetail) }
            .disabled(disabled)
        #else
        HStack(alignment: .firstTextBaseline) {
            OptionLabel(option: option, showsDetail: showsDetail)
            Spacer(minLength: 12)
            Toggle(L(option.title), isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
        .help(L(option.detail))
        #endif
    }
}

/// Setting with several values as a native pop-up menu.
struct OptionPicker: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    var showsDetail = true

    private var selection: Binding<UInt8?> {
        Binding(get: { model.session.settings?.value(option) },
                set: { if let v = $0 { model.setOption(option, v) } })
    }

    private var choices: some View {
        ForEach(option.choices, id: \.value) { choice in
            Text(L(choice.name)).tag(Optional(choice.value))
        }
    }

    var body: some View {
        #if os(iOS)
        // The system menu row: label on the left, the value with its chevrons on the right.
        Picker(selection: selection) { choices } label: { OptionLabel(option: option, showsDetail: showsDetail) }
            .pickerStyle(.menu)
            .disabled(!model.optionWritable(option))
        #else
        HStack(alignment: .firstTextBaseline) {
            OptionLabel(option: option, showsDetail: showsDetail)
            Spacer(minLength: 12)
            Picker(L(option.title), selection: selection) { choices }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .controlSize(.small)
                .disabled(!model.optionWritable(option))
        }
        .help(L(option.detail))
        #endif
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
    private static let speeds = ["Standard", "Slower", "Slowest"]
    private static let holds = ["Standard", "Shorter", "Shortest"]

    private var raw: UInt8? { model.session.settings?.value(option) }

    var body: some View {
        row("Press Speed", Self.speeds, get: { $0 & 0x0F }) { BudsOption.pressTiming(speed: $1, longPress: $0 >> 4) }
        row("Press and Hold Duration", Self.holds, get: { $0 >> 4 }) { BudsOption.pressTiming(speed: $0 & 0x0F, longPress: $1) }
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
                        .help("Not enabled yet: the command is tested on real earbuds first.")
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
        case .verified: return String(localized: "Tested")
        case .experimental: return String(localized: "Experimental")
        case .readOnly: return String(localized: "Read only")
        }
    }

    var body: some View {
        Form {
            #if os(iOS)
            // iPhone: like the system Settings app. Sound on top (used most), the earbuds' options and the app's
            // own settings each one level down, so the page fits on a screen.
            HearingSettingsSection()
                .auraRows()
            Section("Earbuds") {
                page("Noise Control", symbol: "waveform", color: .indigo) { noiseSection }
                page("Playback", symbol: "play.fill", color: .green) { playbackSection }
                page("Controls", symbol: "hand.tap.fill", color: .orange) { controlsSection }
                page("Spatial audio", symbol: "move.3d", color: .blue) { spatialSection }
            }
            .auraRows()
            Section("App") {
                page("Appearance", symbol: "paintpalette.fill", color: .pink) { AppearanceSection() }
                page("Transfer to Another Device", symbol: "arrow.left.arrow.right", color: .teal) { TransferSection() }
                page("Live Activity", symbol: "platter.filled.top.iphone", color: .purple) { LiveActivitySection() }
                LanguagePicker()
            }
            .auraRows()
            Section {
                page("About These Earbuds", symbol: "info", color: .gray) { infoSection }
            } footer: {
                lockNote
            }
            .auraRows()
            #else
            HearingSettingsSection()
            playbackSection
            noiseSection
            controlsSection
            spatialSection
            AppearanceSection()
            TransferSection()
            Section("General") {
                LanguagePicker()
                LaunchAtLoginToggle()
                AutomaticUpdatesToggle()
            }
            infoSection
            #endif
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 460)
        // As tall as the content, but never taller than the screen: the rest scrolls.
        .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) - 80)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }

    private var playbackSection: some View {
        Section("Playback") {
            OptionToggle(option: .wearDetection)
            OptionToggle(option: .gameMode)
        }
        .auraRows()
    }

    private var noiseSection: some View {
        Section("Microphones and noise cancellation") {
            OptionPicker(option: .ancFilter)
            OptionToggle(option: .conversationAwareness)
            OptionToggle(option: .windNoise)
            OptionPicker(option: .windSensitivity)
        }
        .auraRows()
    }

    private var controlsSection: some View {
        Section {
            PressSensitivitySlider(option: .pressSensitivityLeft)
            PressSensitivitySlider(option: .pressSensitivityRight)
            PressTimingPickers()
            OptionPicker(option: .endCall)
        } header: {
            Text("Controls")
        } footer: {
            Text("Applies to pressing the stem. What a press does is set in your device's Bluetooth settings.")
        }
        .auraRows()
    }

    private var spatialSection: some View {
        Section("Spatial audio") {
            OptionPicker(option: .headTracking)
        }
        .auraRows()
    }

    private var infoSection: some View {
        Section {
            LabeledContent("Device", value: model.deviceName)
            LabeledContent("Chip", value: model.session.chip?.name ?? "–")
            LabeledContent("Firmware", value: model.session.chip?.firmware ?? "–")
            LabeledContent("Access", value: accessText)
            LabeledContent("App version", value: Self.appVersion)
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
            #if os(macOS)
            lockNote
            #endif
        }
        .auraRows()
    }

    @ViewBuilder private var lockNote: some View {
        if !model.unapprovedOptions.isEmpty {
            Label("Settings with a lock are shown but cannot be changed yet. The commands are tested on real earbuds first.", systemImage: "lock.fill")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    #if os(iOS)
    /// One row that opens a settings page, with a coloured icon like the system Settings app.
    private func page(_ title: LocalizedStringKey, symbol: String, color: Color,
                      @ViewBuilder content: @escaping () -> some View) -> some View {
        NavigationLink {
            Form { content() }
                .formStyle(.grouped)
                .auraPage()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            SettingsIconLabel(title: title, symbol: symbol, color: color)
        }
    }
    #endif
}

#if os(iOS)
/// A settings row's title with a white symbol on a coloured rounded square (the system Settings look).
struct SettingsIconLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: .rect(cornerRadius: 8, style: .continuous))
        }
    }
}
#endif

#if os(iOS)
/// Dynamic Island: the active EQ, and buttons to switch between the user's own EQs.
private struct LiveActivitySection: View {
    @Environment(AppModel.self) private var model
    @AppStorage(LiveEQController.enabledKey) private var enabled = false

    var body: some View {
        Section {
            Toggle("In the Dynamic Island", isOn: $enabled)
                .onChange(of: enabled) { _, on in LiveEQController.shared.setEnabled(on) }
                .disabled(!LiveEQController.shared.available)
        } header: {
            Text("Live Activity")
        } footer: {
            if !LiveEQController.shared.available {
                Text("Live Activities are turned off for FlyEQ (Settings › FlyEQ).")
            } else if model.customEQs.isEmpty {
                Text("Shows your EQ in the Dynamic Island and on the Lock Screen. Create a custom EQ first to switch there.")
            } else {
                Text("Shows your EQ in the Dynamic Island and on the Lock Screen. Tap to switch between your custom EQs. iOS ends it after 8 hours; it starts again the next time you open FlyEQ.")
            }
            if LiveEQStore.group == nil {
                Label("Widgets need an App Group, which this signature does not include, so they only show “Open FlyEQ”. The Dynamic Island still works.", systemImage: "exclamationmark.triangle")
            }
        }
        .font(.app(.body))
    }
}
#endif
