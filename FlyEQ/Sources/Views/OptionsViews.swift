import RaceKit
import SwiftUI

// MARK: - Single controls

/// On/off setting as a native switch, with its explanation as caption (iOS) or tooltip (macOS).
struct OptionToggle: View {
    @Environment(AppModel.self) private var model
    let option: BudsOption
    var showsDetail = true

    private var isOn: Binding<Bool> {
        Binding(get: { model.settings?.isOn(option) ?? false },
                set: { on in if let v = on ? option.onValue : option.offValue { model.setOption(option, v) } })
    }

    private var disabled: Bool { !model.optionWritable(option) || model.settings?.isOn(option) == nil }

    var body: some View {
        if model.optionShown(option) { row }
    }

    @ViewBuilder private var row: some View {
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
        Binding(get: { model.settings?.value(option) },
                set: { if let v = $0 { model.setOption(option, v) } })
    }

    private var choices: some View {
        ForEach(option.choices, id: \.value) { choice in
            Text(L(choice.name)).tag(Optional(choice.value))
        }
    }

    var body: some View {
        if model.optionShown(option) { row }
    }

    @ViewBuilder private var row: some View {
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

    private var stored: Double? { model.settings?.value(option).map(Double.init) }

    private static let standard = Double(BudsOption.pressSensitivityDefault)
    private var shown: Double { dragging ?? stored ?? Self.standard }

    var body: some View {
        if model.optionShown(option) { row }
    }

    @ViewBuilder private var row: some View {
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
            Slider(value: Binding(get: { shown },
                                  set: { dragging = $0 }),
                   in: Double(BudsOption.pressSensitivityRange.lowerBound)...Double(BudsOption.pressSensitivityRange.upperBound),
                   step: 5) { editing in
                guard !editing, let v = dragging else { return }
                model.setOption(option, UInt8(v))
                dragging = nil
            }
            .disabled(!model.optionWritable(option) || stored == nil)
            .dragFeedback(shown) { _, new in new == Self.standard }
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

    private var raw: UInt8? { model.settings?.value(option) }

    var body: some View {
        if model.optionShown(BudsOption.pressTiming) { row }
    }

    @ViewBuilder private var row: some View {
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
            if model.noiseControl == .anc {
                OptionPicker(option: .ancFilter, showsDetail: false)
            }
            OptionToggle(option: .conversationAwareness, showsDetail: false)
        }
    }
}

// MARK: - Settings (rarely changed)

#if os(macOS)
/// Reports the page's natural height when the settings window measures it (`SettingsTabsController`), but on screen is
/// only as tall as the window. A page that grows while it is open (the history unfolds) then scrolls to its end
/// instead of reaching out of the window.
private struct FillsWindow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let page = subviews.first else { return .zero }
        // The measuring proposes an endless height, a window never comes close to this.
        if let height = proposal.height, height < 10_000 {
            return CGSize(width: page.sizeThatFits(proposal).width, height: height)
        }
        return page.sizeThatFits(.init(width: proposal.width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}
#endif

/// Settings window (macOS) / settings screen (iOS): options that are rarely changed, plus device info.
struct BudsSettingsView: View {
    @Environment(AppModel.self) private var model

    #if os(macOS)
    /// The Mac settings window's toolbar tabs; nil shows every section on one page.
    enum Pane: CaseIterable {
        case sound, earbuds, app, about

        var title: String {
            switch self {
            case .sound: String(localized: "Sound")
            case .earbuds: String(localized: "Earbuds")
            case .app: String(localized: "App")
            case .about: String(localized: "About")
            }
        }

        var symbol: String {
            switch self {
            case .sound: "ear"
            case .earbuds: "earbuds"
            case .app: "gearshape"
            case .about: "info.circle"
            }
        }
    }

    var pane: Pane?
    #endif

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
        case .experimental: return model.isConfirmedModel ? String(localized: "Supported") : String(localized: "Experimental")
        case .readOnly: return String(localized: "Read only")
        }
    }

    var body: some View {
        #if os(macOS)
        FillsWindow { form }
        #else
        form
        #endif
    }

    private var form: some View {
        Form {
            #if os(iOS)
            // iPhone: like the system Settings app. Sound on top (used most), the earbuds' options and the app's
            // own settings each one level down, so the page fits on a screen.
            HearingSettingsSection()
                .auraRows()
            Section {
                // Another profile shown while other earbuds are connected: their settings would be the wrong ones.
                if model.viewsOtherThanConnected {
                    OtherProfileNote()
                } else {
                    if hasNoiseOptions { page("Noise Control", symbol: "waveform") { noiseSection } }
                    page("Playback", symbol: "play.fill") {
                        playbackSection
                        if model.optionShown(.headTracking) { spatialSection }
                    }
                    if hasControls { page("Controls", symbol: "hand.tap.fill") { controlsSection } }
                    if !model.extraReadings.isEmpty {
                        page("More from the Earbuds", symbol: "list.bullet.rectangle") { ExtraSettingsSections() }
                    }
                }
                if HelpView.isShown(model) {
                    NavigationLink { HelpView() } label: { SettingsIconLabel(title: "Help", symbol: "questionmark.circle.fill") }
                }
                page("About These Earbuds", symbol: "info.circle") { infoSection }
            } header: {
                Text("Earbuds")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !model.isReady, !model.viewsOtherThanConnected { offlineNote }
                    lockNote
                }
            }
            .auraRows()
            Section("App") {
                page("Appearance", symbol: "paintpalette.fill") { AppearanceSection() }
                page("Transfer to Another Device", symbol: "arrow.left.arrow.right") { TransferSection() }
                LanguagePicker()
                if BassFixEntry.isShown(model) {
                    NavigationLink { ExperimentalSettingsView() } label: {
                        SettingsIconLabel(title: "Experimental Settings", symbol: "flask.fill")
                    }
                }
            }
            .auraRows()
            appInfoSection
            #else
            if pane == nil || pane == .sound {
                HearingSettingsSection()
                DescribeTunerSection()
                if BassFixEntry.isShown(model) {
                    Section("Experimental Settings") {
                        HeadphonesColorEntry()
                        BassFixEntry()
                    }
                }
            }
            if pane == nil || pane == .earbuds, HelpView.isShown(model) {
                Section {
                    LabeledContent("Guides and tips for your headphones") { Button("Open Help") { MenuBarController.shared?.showHelp() } }
                }
            }
            if pane == nil || pane == .earbuds, model.viewsOtherThanConnected {
                Section { OtherProfileNote() }
            } else if pane == nil || pane == .earbuds {
                if !model.isReady { Section { offlineNote } }
                playbackSection
                if hasNoiseOptions { noiseSection }
                if hasControls { controlsSection }
                if model.optionShown(.headTracking) { spatialSection }
                ExtraSettingsSections()
            }
            if pane == nil || pane == .app {
                AppearanceSection()
                TransferSection()
                Section("General") {
                    LanguagePicker()
                    LaunchAtLoginToggle()
                    AutomaticUpdatesToggle()
                }
            }
            if pane == nil || pane == .about {
                infoSection
                appInfoSection
            }
            #endif
        }
        .formStyle(.grouped)
        .auraPage()
        .animation(.smooth, value: model.pageLayout)
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 460)
        #endif
    }

    /// BES2600 earbuds have none of these: no empty pages for them.
    private var hasNoiseOptions: Bool {
        model.showsTransparencyLevel
            || [BudsOption.ancFilter, .conversationAwareness, .windNoise, .windSensitivity].contains(where: model.optionShown)
    }

    private var hasControls: Bool {
        [BudsOption.pressSensitivityLeft, .pressSensitivityRight, .pressTiming, .endCall].contains(where: model.optionShown)
    }

    private var playbackSection: some View {
        Section {
            OptionToggle(option: .wearDetection)
            OptionToggle(option: .gameMode)
        } header: {
            #if os(macOS)
            Text("Playback")  // on the iPhone the page is named that already
            #endif
        }
        .auraRows()
    }

    private var noiseSection: some View {
        Section {
            OptionPicker(option: .ancFilter)
            TransparencyLevelSlider().liveRow()
            OptionToggle(option: .conversationAwareness)
            OptionToggle(option: .windNoise)
            OptionPicker(option: .windSensitivity)
        } header: {
            #if os(macOS)
            Text("Microphones and noise cancellation")
            #endif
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
            #if os(macOS)
            Text("Controls")
            #endif
        } footer: {
            if !model.isHeadphones {
                Text("Applies to pressing the stem. What a press does is set in your device's Bluetooth settings.")
            }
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
            // Not connected (or other earbuds are): what the profile remembers.
            LabeledContent("Chip", value: model.shownChipName ?? "–")
            LabeledContent("Firmware", value: (model.isReady ? model.session.chip?.firmware : model.currentProfile?.firmware) ?? "–")
            if model.isReady, let build = model.session.buildInfo, !build.summary.isEmpty {
                LabeledContent("Firmware build", value: build.summary)
                    .help(build.sdk)
            }
            if model.isReady, !model.session.isBES {
                AudioLinkRow()
            }
            if let kind = model.connectionKind {
                LabeledContent("Connection", value: kind)
            }
            LabeledContent("Access", value: accessText)
            // Always offered: besides the diagnostics report, the gallery's "My Earbuds" filter goes by the model.
            if model.isReady, let key = CloneModels.key(chipName: model.session.chip?.name) {
                ModelPicker(key: key, candidates: CloneModels.candidates(chipName: model.session.chip?.name),
                            detected: model.detectedModel)
            }
            DiagnosticsExportRow()
            if !model.isReady {
                UnknownDevicesButton(prominent: false)
            }
            if model.isReady, model.session.writeAccess != .verified, !model.session.isBES {
                FunctionTestButton(prominent: false)
            }
            #if os(macOS)
            if model.isReady, model.session.writeAccess != .verified, HRBuild.mightBeHR(chipName: model.session.chip?.name) {
                HRCheckRow()
            }
            #endif
        } header: {
            #if os(macOS)
            Text("About These Earbuds")
            #endif
        } footer: {
            #if os(macOS)
            lockNote
            #endif
        }
        .auraRows()
    }

    /// The app itself, apart from the earbuds: always there, whichever profile is shown.
    private var appInfoSection: some View {
        Section("About FlyEQ") {
            LabeledContent("App version", value: Self.appVersion)
            #if os(iOS)
            // The first-launch setup with its intro, again (the Mac has "Setup …" in the menu). Nothing is reset.
            Button {
                UserDefaults.standard.set(false, forKey: SetupView.doneKey)
            } label: {
                SettingsIconLabel(title: "Show setup again", symbol: "sparkles")
            }
            NavigationLink { LogView() } label: {
                SettingsIconLabel(title: "Debug-Log", symbol: "list.bullet.rectangle")
            }
            #endif
        }
        .auraRows()
    }

    private var offlineNote: some View {
        Text("Connect your earbuds to change these settings.")
            .font(.app(.footnote))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var lockNote: some View {
        if !model.unapprovedOptions.isEmpty {
            Label("Settings with a lock are shown but cannot be changed yet. The commands are tested on real earbuds first.", systemImage: "lock.fill")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    #if os(iOS)
    /// One row that opens a settings page.
    private func page(_ title: LocalizedStringKey, symbol: String,
                      @ViewBuilder content: @escaping () -> some View) -> some View {
        NavigationLink {
            Form { content() }
                .formStyle(.grouped)
                .auraPage()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            SettingsIconLabel(title: title, symbol: symbol)
        }
    }
    #endif
}

#if os(iOS)
/// A settings row's title with its symbol in the accent colour, at one width so the titles line up.
struct SettingsIconLabel: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 28)
        }
    }
}
#endif

/// Codec, bit rate and latency of the Bluetooth audio stream, as the earbuds report them (`0x0CCF`, read only).
/// Read while the row is on screen; the buds know it only while audio plays.
private struct AudioLinkRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LabeledContent("Audio") {
            if let link = model.session.audioLink {
                Text(link.summary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            } else {
                Text("Only while audio plays")
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.smooth, value: model.session.audioLink)
        .liveRow()
        .task {
            while !Task.isCancelled {
                // Every 5 s while the buds report a codec; otherwise (no audio, or buds without this query, which
                // answer FF) every 30 s, so the log the diagnostics report carries is not filled with it.
                let link = await model.session.readAudioLink()
                try? await Task.sleep(for: .seconds(link == nil ? 30 : 5))
            }
        }
    }
}

// MARK: - Transparency level

/// Transparency level (`TransparencyGain`): −6 … +6 dB in 1 dB steps, snapping to Standard (0), Clearer (+3) and
/// Clearest (+6) with a firmer haptic there. Written when the slider is released. Lives in Settings (set once: the
/// buds keep it, or FlyEQ does for the Max V3 TB); changeable only while transparency is on, because the buds apply the gain to the mode that plays.
struct TransparencyLevelSlider: View {
    @Environment(AppModel.self) private var model
    @State private var dragging: Double?

    /// dB values that snap: within `snapRadius` of one the thumb sticks to it.
    private static let detents = TransparencyGain.detents.map { Double($0) / 100 }
    private static let snapRadius = 0.75
    private static let range = Double(TransparencyGain.range.lowerBound) / 100...Double(TransparencyGain.range.upperBound) / 100

    private var stored: Double? { model.transparencyLevel.map { Double($0) / 100 } }
    /// While dragging the finger's value, while writing the value on its way (so the thumb does not jump back to the
    /// old one until the buds confirm), else what the buds report.
    private var shown: Double { dragging ?? model.pendingTransparency.map { Double($0) / 100 } ?? stored ?? 0 }

    static func snapped(_ v: Double) -> Double {
        if let d = detents.first(where: { abs($0 - v) <= snapRadius }) { return d }
        return v.rounded()
    }

    static func detentLabel(_ db: Double) -> LocalizedStringKey {
        switch db {
        case 3: "Clearer"
        case 6: "Clearest"
        default: "Standard"
        }
    }

    /// What the level does, under the slider.
    static func detail(_ db: Double) -> LocalizedStringKey {
        switch db {
        case ..<0: "Softer surroundings, for loud places."
        case 0: "Standard transparency."
        case ...3: "Clearer voices, a little more hiss in quiet rooms."
        default: "Clearest voices, noticeable hiss in quiet rooms."
        }
    }

    private var active: Bool { model.transparencyLevelActive }

    var body: some View {
        if model.showsTransparencyLevel {
            row.task { if model.session.transparencyGain == nil { await model.session.readTransparencyGain() } }
        }
    }

    private var row: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Transparency Level")
                Spacer(minLength: 12)
                Text(TransparencyGain.label(Int(shown * 100)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: shown))
                Button("Standard") { model.setTransparencyGain(0) }
                    .buttonStyle(.borderless)
                    .disabled(stored == nil || shown == 0)
            }
            slider
            labels
            Text(active ? Self.detail(shown) : "Turn on Transparency to change it.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            if model.session.forgetsTransparencyGain {
                Text("The headphones forget this level in the case. FlyEQ sets it again while it is connected.")
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.smooth, value: shown)
        .dragFeedback(shown) { _, new in Self.detents.contains(new) }
        .disabled(stored == nil || !active)
    }

    private var binding: Binding<Double> {
        Binding(get: { shown }, set: { dragging = Self.snapped($0) })
    }

    @ViewBuilder private var slider: some View {
        let done: (Bool) -> Void = { editing in
            guard !editing, let v = dragging else { return }
            model.setTransparencyGain(Int(v * 100))
            dragging = nil
        }
        if #available(iOS 26, macOS 26, *) {
            Slider(value: binding, in: Self.range, neutralValue: 0,
                   label: { Text("Transparency Level") },
                   ticks: {
                       SliderTickContentForEach(Array(stride(from: Self.range.lowerBound, through: Self.range.upperBound,
                                                             by: 1)), id: \.self) { db in
                           SliderTick(db)
                       }
                   },
                   onEditingChanged: done)
            .labelsHidden()
        } else {
            Slider(value: binding, in: Self.range, step: 1, onEditingChanged: done) { Text("Transparency Level") }
                .labelsHidden()
        }
    }

    /// Standard / Clearer / Clearest under their places on the track.
    private var labels: some View {
        TrackLabelLayout(fractions: Self.detents.map { ($0 - Self.range.lowerBound) / (Self.range.upperBound - Self.range.lowerBound) }) {
            ForEach(Self.detents, id: \.self) { db in
                Text(Self.detentLabel(db))
                    .font(.app(.caption2))
                    .foregroundStyle(abs(shown - db) < 0.01 ? .primary : .secondary)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Places each label centred under its spot on a slider track (`fractions` of the width, inset by the thumb), kept
/// inside the bounds. A layout instead of a GeometryReader, so the labels sit right in every frame of a transition.
private struct TrackLabelLayout: Layout {
    let fractions: [Double]
    var inset: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let track = max(bounds.width - 2 * inset, 0)
        for (sub, f) in zip(subviews, fractions) {
            let w = sub.sizeThatFits(.unspecified).width
            let x = min(max(bounds.minX + inset + track * f - w / 2, bounds.minX), bounds.maxX - w)
            sub.place(at: CGPoint(x: x, y: bounds.minY), proposal: .unspecified)
        }
    }
}
