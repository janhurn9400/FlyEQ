import RaceKit
import SwiftUI

/// Where to report earbuds that are not supported yet (diagnostics export, captures).
enum AppLinks {
    static let repo = URL(string: "https://github.com/janhurn9400/FlyEQ")!
    static let newIssue = URL(string: "https://github.com/janhurn9400/FlyEQ/issues/new")!
    static let contributing = URL(string: "https://github.com/janhurn9400/FlyEQ/blob/main/CONTRIBUTING.md")!
}

/// First launch: welcome, look (Standard or Aura), then connect the earbuds and show what FlyEQ can do with
/// their chip. Unsupported earbuds get the way to a diagnostics export instead. Earbuds that can take the hearing
/// features get a last, voluntary step: describe a sound, Find my sound or the hearing test, or later.
struct SetupView: View {
    static let doneKey = "setup.done"
    /// Debug: `-showSetup` shows the setup even after it was finished.
    #if DEBUG
    nonisolated(unsafe) static var forced = ProcessInfo.processInfo.arguments.contains("-showSetup")
    #elseif FORCE_SETUP
    // Test builds (`SWIFT_ACTIVE_COMPILATION_CONDITIONS=FORCE_SETUP`): the setup and its intro on every launch.
    nonisolated(unsafe) static var forced = true
    #else
    nonisolated(unsafe) static var forced = false
    #endif

    @Environment(AppModel.self) private var model
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppearanceMode.key) private var mode: AppearanceMode = .system
    @Environment(\.colorScheme) private var scheme
    @State private var step = Step.welcome
    var onDone: () -> Void

    enum Step: Int, CaseIterable { case welcome, look, earbuds, personalize }

    /// The voluntary last step needs connected earbuds that can take the hearing features.
    private var offersPersonalize: Bool { model.isReady && model.canUseHearing }

    private var steps: [Step] { offersPersonalize ? Step.allCases : [.welcome, .look, .earbuds] }

    private func step(after s: Step, by offset: Int) -> Step? {
        guard let i = steps.firstIndex(of: s), steps.indices.contains(i + offset) else { return nil }
        return steps[i + offset]
    }

    private var auraTheme: PresetTheme? {
        style == .aura ? AppStyle.auraTheme(index: auraIndex, custom: auraCustom) : nil
    }

    /// The wave intro plays before the first page, unless Reduce Motion is on.
    @State private var intro = WaveIntro.plays
    /// After the intro has said welcome, the first page doesn't say it again.
    private let introPlayed = WaveIntro.plays

    var body: some View {
        Group {
            if intro {
                WaveIntro(onDone: { intro = false }) { insets in
                    page
                        .padding(.top, insets.top)
                        .padding(.bottom, insets.bottom)
                        .background { background }
                }
                .transition(.identity)
            } else {
                page.background { background }
            }
        }
        // Setup runs in a fullScreenCover, which doesn't pick up the root's preferredColorScheme when the mode
        // changes while it's open; applying it here makes the Appearance picker switch light/dark live.
        .preferredColorScheme(mode.scheme)
        #if os(macOS)
        .frame(width: 520, height: 620)
        #endif
    }

    private var page: some View {
        VStack(spacing: 0) {
            ZStack {
                switch step {
                case .welcome: welcome.transition(.page)
                case .look: look.transition(.page)
                case .earbuds: earbuds.transition(.page)
                case .personalize: personalize.transition(.page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(28)
        .animation(.smooth(duration: 0.45), value: step)
        .animation(.smooth, value: style)
        .animation(.smooth, value: model.newEarbuds)
    }


    @ViewBuilder
    private var background: some View {
        if let theme = auraTheme {
            // Same as the app: dark aura, or bright frosted glass over the colours in light mode.
            ZStack {
                AuraBlobs(theme: theme)
                if scheme == .light { Color.white.opacity(0.45) }
            }
            .ignoresSafeArea()
        } else {
            #if os(macOS)
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            #else
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            #endif
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 18) {
            LanguagePicker()
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
            Spacer()
            if !introPlayed {
                AppMark()
                    .frame(width: 112, height: 112)
                    .shadow(color: Color(red: 0.4, green: 0.45, blue: 1).opacity(0.55), radius: 30)
            }
            VStack(spacing: 6) {
                Group {
                    if introPlayed { Text("Good to know") } else { Text("Welcome to FlyEQ") }
                }
                .font(.app(.largeTitle, weight: .bold))
                Text("Battery, noise control and a fully adjustable EQ for earbuds and headphones with an Airoha or BES chip.")
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                point("lock.shield", String(localized: "FlyEQ only sends verified settings commands. The firmware is never changed."))
                point("antenna.radiowaves.left.and.right", String(localized: "The earbuds stay connected as headphones as usual; FlyEQ uses an additional control channel."))
            }
            .frame(maxWidth: 400)
            Spacer()
        }
        .padding(.horizontal, 8)
    }

    private var look: some View {
        VStack(spacing: 22) {
            title(String(localized: "Appearance"), String(localized: "Choose how FlyEQ looks. You can change this later in Settings."))
            HStack(spacing: 14) {
                styleCard(.standard)
                styleCard(.aura)
            }
            // Same height for both cards, whichever description needs more lines.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 420)
            if style == .aura {
                HStack(spacing: 6) {
                    AuraThemePicker(selection: $auraIndex)
                    CustomAuraButton(selection: $auraIndex, stored: $auraCustom)
                }
                .transition(.opacity)
            }
            Picker("Mode", selection: $mode) {
                ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            #if os(macOS)
            .onChange(of: mode) { _, m in m.apply() }
            #endif
            Spacer()
            #if os(macOS)
            VStack(alignment: .leading, spacing: 4) {
                LaunchAtLoginToggle()
                    .font(.app(.body, weight: .medium))
                Text("FlyEQ starts quietly in the menu bar when you log in to your Mac.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            .toggleStyle(.switch)
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 16, style: .continuous))
            #endif
        }
    }

    private var earbuds: some View {
        // Scrolls when the chip card and the offer to help do not fit (small screens), so the footer stays visible.
        ScrollView {
            VStack(spacing: 18) {
                title(String(localized: "Connect your earbuds"), String(localized: "FlyEQ detects the chip in your earbuds and shows what it can do."))
                // New earbuds are added here first (their own profile), then their chip check shows.
                if let new = model.newEarbuds {
                    NewEarbudsCard(new: new)
                        .padding(16)
                        .frame(maxWidth: 420)
                        .background(AppColor.card, in: .rect(cornerRadius: 22))
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    EarbudsCheck()
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private var personalize: some View {
        ScrollView {
            VStack(spacing: 22) {
                title(String(localized: "Personalize your sound"),
                      String(localized: "Optional. You can do all of this later in the app, too."))
                VStack(spacing: 12) {
                    // With the list full (setup opened again) there is no room for the EQ it would make.
                    if model.canAddEQ {
                        choice("sparkles", String(localized: "Describe Your Sound"),
                               String(localized: "Do you like a factory EQ, but something bothers you? Just say it in your own words, like “less harsh, a bit more bass”.")) {
                            finish { Self.openDescribe(model) }
                        }
                    }
                    choice("music.note.list", String(localized: "Find My Sound"),
                           String(localized: "Compare two versions of your own music at a time and get an EQ to your taste.")) {
                        finish { SoundFinder.open(model, after: Self.handover) }
                    }
                    choice("ear", String(localized: "Hearing Test"),
                           String(localized: "About 5 minutes with quiet tones. FlyEQ then boosts the pitches you hear less well in every EQ.")) {
                        finish { Self.openHearingTest(model) }
                    }
                }
                .frame(maxWidth: 420)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    /// The setup closes first; what was picked opens once it is gone.
    private func finish(then open: () -> Void) {
        onDone()
        open()
    }

    #if os(iOS)
    private static let handover: Duration = .milliseconds(600)
    #else
    private static let handover: Duration = .zero
    #endif

    /// A new EQ on the tuning that plays now, opened with its "Describe your sound"; left without a wish it goes again.
    private static func openDescribe(_ model: AppModel) {
        Task { @MainActor in
            #if os(iOS)
            try? await Task.sleep(for: handover)
            model.describeRequest = model.newCustom()
            #else
            if let id = model.newCustom() { MenuBarController.shared?.showDescribe(new: id) }
            #endif
        }
    }

    private static func openHearingTest(_ model: AppModel) {
        #if os(iOS)
        Task { @MainActor in
            try? await Task.sleep(for: handover)
            model.sheetSource = nil
            model.hearingTestSheet = HearingSheet(adjust: false)
        }
        #else
        MenuBarController.shared?.showHearingTest()
        #endif
    }

    private func choice(_ symbol: String, _ name: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(AppColor.accent)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.app(.headline, weight: .demiBold))
                    Text(detail)
                        .font(.app(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Pieces

    private func next() {
        if let next = self.step(after: step, by: 1) { step = next } else { onDone() }
    }

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Back") { step = self.step(after: step, by: -1) ?? .welcome }
                    .glassButton()
                    .oneLine()
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(steps, id: \.self) { s in
                    Circle().fill(.primary.opacity(s == step ? 0.8 : 0.25)).frame(width: 6, height: 6)
                }
            }
            Spacer()
            // "Later" only skips: plain glass, so the two choices above stay the page's main actions.
            if step == .personalize {
                Button(nextTitle, action: next).glassButton().oneLine()
            } else {
                Button(nextTitle, action: next).prominentButton().oneLine()
                    .disabled(waitsForEarbuds)
            }
        }
        .controlSize(.large)
        .font(.app(.body, weight: .demiBold))
        .padding(.top, 12)
    }

    /// The first time, the app opens only with earbuds added: without them there is nothing to show, and an EQ made
    /// without hearing it would play on the first earbuds that connect. Earbuds FlyEQ cannot control get the
    /// report on this page instead; once a profile exists the app opens and waits for its earbuds.
    private var waitsForEarbuds: Bool { step == .earbuds && model.profiles.isEmpty }

    private var nextTitle: String {
        switch step {
        case .welcome: String(localized: "Let's go")
        case .look: String(localized: "Continue")
        case .earbuds:
            offersPersonalize || waitsForEarbuds ? String(localized: "Continue")
                : model.isReady ? String(localized: "Done") : String(localized: "Connect later")
        case .personalize: String(localized: "Later")
        }
    }

    private func title(_ t: String, _ sub: String) -> some View {
        VStack(spacing: 6) {
            Text(t).font(.app(.title, weight: .bold))
            Text(sub)
                .font(.app(.body))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(AppColor.accent)
                .frame(width: 24)
            Text(text)
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func styleCard(_ s: AppStyle) -> some View {
        let selected = style == s
        return Button {
            style = s
        } label: {
            VStack(spacing: 10) {
                StylePreview(style: s, theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom))
                    .frame(height: 150)
                Text(s.title).font(.app(.headline, weight: .demiBold))
                Text(s == .aura ? String(localized: "Glass with a colour glow") : String(localized: "Native look, light or dark"))
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(.primary.opacity(selected ? 0.1 : 0.04), in: .rect(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(selected ? AppColor.accent : .primary.opacity(0.12), lineWidth: selected ? 2 : 1)
            }
            .overlay {
                // Until Aura is picked, a ring in its colours slowly circles the card: an invitation, not a default.
                if s == .aura, !selected {
                    AuraInviteRing(theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom))
                        .transition(.opacity)
                }
            }
            // The selection reads from the checkmark, not only the border: the Aura card's ring is colourful too.
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? AnyShapeStyle(AppColor.accent) : AnyShapeStyle(Color.secondary.opacity(0.5)))
                    .background(Circle().fill(.background).padding(2))
                    .contentTransition(.symbolEffect(.replace))
                    .padding(8)
            }
            .animation(.smooth(duration: 0.25), value: selected)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: style)
    }
}

private extension AnyTransition {
    static var page: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: 30)), removal: .opacity.combined(with: .offset(x: -30)))
    }
}

/// A ring in the aura's colours that turns slowly around the Aura card (still when Reduce Motion is on).
private struct AuraInviteRing: View {
    let theme: PresetTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = [0, 2, 4, 8].map { theme.colors[$0] } + [theme.colors[0]]
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 5) / 5
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AngularGradient(colors: colors, center: .center, angle: .degrees(turn * 360)), lineWidth: 1.5)
                .opacity(0.7)
        }
        .allowsHitTesting(false)
    }
}

/// A small mock of the menu in either look.
private struct StylePreview: View {
    let style: AppStyle
    let theme: PresetTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            if style == .aura {
                AuraBlobs(theme: theme, phase: 3)
                if scheme == .light { Color.white.opacity(0.45) }
            } else if scheme == .dark {
                LinearGradient(colors: [Color(white: 0.2), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [Color(white: 0.96), Color(white: 0.88)], startPoint: .top, endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Capsule().frame(height: 18)
                    }
                }
                .opacity(0.22)
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 6) {
                        Circle().frame(width: 10, height: 10).opacity(i == 0 ? 0.9 : 0.3)
                        Capsule().frame(width: CGFloat(70 - i * 12), height: 7).opacity(0.5)
                    }
                }
            }
            .foregroundStyle(scheme == .dark ? Color.white : Color.black)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.15), lineWidth: 1))
    }
}

/// Live connection state and, once connected, the chip with what works on it.
struct EarbudsCheck: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            status
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 18, style: .continuous))
            if model.isReady, let chip = model.session.chip {
                features(chip)
            } else if model.isReady, model.session.chipUnknown {
                unsupported(nil)
            } else if let hint = model.hint {
                Text(hint)
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if model.offersUnknownReport {
                    UnknownEarbudsCard()
                        .padding(16)
                        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 18, style: .continuous))
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: 440)
        .animation(.smooth, value: model.isReady)
        .animation(.smooth, value: model.offersUnknownReport)
        .animation(.smooth, value: model.session.chip)
        .animation(.smooth, value: model.session.chipUnknown)
        .animation(.smooth, value: model.hint)
    }

    private var status: some View {
        HStack(spacing: 14) {
            Image(systemName: model.budsSymbol)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 26))
                .foregroundStyle(model.isReady ? AppColor.accent : .secondary)
                .symbolEffect(.pulse, isActive: !model.isReady)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isReady ? model.deviceName : model.statusText)
                    .font(.app(.headline, weight: .demiBold))
                    .lineLimit(1)
                if model.isReady {
                    Text(chipLine).font(.app(.callout)).foregroundStyle(.secondary)
                        // Chip and firmware wrap next to the badge instead of being cut off.
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if model.isReady, model.session.chip == nil, !model.session.chipUnknown {
                ProgressView().controlSize(.small)
            } else if model.isReady {
                badge
                    .font(.app(.callout, weight: .demiBold))
                    .fixedSize()
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var chipLine: String {
        if let chip = model.session.chip {
            return [chip.shortName, chip.firmware].compactMap { $0 }.joined(separator: " · ")
        }
        return model.session.chipUnknown ? String(localized: "Chip not readable") : String(localized: "Reading chip …")
    }

    @ViewBuilder
    private var badge: some View {
        switch model.session.writeAccess {
        case .verified: Label("Supported", systemImage: "checkmark.seal.fill").foregroundStyle(AppColor.good)
        case .experimental:
            if model.isConfirmedModel {
                Label("Supported", systemImage: "checkmark.seal.fill").foregroundStyle(AppColor.good)
            } else {
                Label("Experimental", systemImage: "flask.fill").foregroundStyle(AppColor.warn)
            }
        case .readOnly: Label("Read only", systemImage: "eye.fill").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func features(_ chip: ChipInfo) -> some View {
        switch model.session.writeAccess {
        case .verified:
            VStack(alignment: .leading, spacing: 8) {
                row(true, String(localized: "Battery for left, right and the case"))
                row(true, String(localized: "Noise control: off, ANC, transparency, adaptive"))
                row(true, String(localized: "EQ presets, your own EQs and EQs from the gallery"))
                row(true, String(localized: "More settings (wear detection, game mode …)"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .experimental:
            if model.session.isBES {
                VStack(alignment: .leading, spacing: 8) {
                    row(true, String(localized: "Battery for left, right and the case"))
                    row(model.session.allowsCustomEQ, String(localized: "Custom EQ, and back to the original one"))
                    row(model.canSetNoise, String(localized: "Noise control"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if model.isConfirmedModel {
                VStack(alignment: .leading, spacing: 8) {
                    row(true, String(localized: "Battery for left, right and the case"))
                    row(true, String(localized: "Noise control"))
                    row(true, String(localized: "EQ presets, your own EQs and EQs from the gallery"))
                    row(true, String(localized: "Clean Bass, so loud music doesn't get quieter with every beat"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(chip.shortName) speaks the same control channel as the tested earbuds but has not been tested itself. FlyEQ reads every change back and reports what did not take effect.")
                        .font(.app(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    contribute
                }
            }
        case .readOnly:
            unsupported(chip)
        }
    }

    private func unsupported(_ chip: ChipInfo?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chip.map { String(localized: "\($0.shortName) is not supported yet.") } ?? String(localized: "The chip of these earbuds could not be read."))
                .font(.app(.headline, weight: .demiBold))
            Text("FlyEQ only shows information and sends no settings. You can help add support for your earbuds:")
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            contribute
        }
    }

    /// The offer to run the function test, and the way to a report and an issue on GitHub.
    private var contribute: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Want to help?", systemImage: "hands.sparkles")
                .font(.app(.headline, weight: .demiBold))
            Text(model.session.writeAccess == .experimental
                 ? String(localized: "A short test run (about 3 minutes) shows which features really work on these earbuds. You start each step yourself and just tap what you hear.")
                 : String(localized: "A short test run watches what these earbuds report. FlyEQ sends them nothing; you just tap what happens."))
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            FunctionTestButton()
                .controlSize(.large)
                .font(.app(.callout, weight: .demiBold))
            Text("At the end you save a report and attach it to a GitHub issue. Nothing is sent automatically.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { openURL(AppLinks.newIssue) } label: {
                    Label("Open issue", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                }
                Button { openURL(AppLinks.contributing) } label: {
                    Label("Guide", systemImage: "book").oneLine().frame(maxWidth: .infinity)
                }
            }
            .glassButton()
            .controlSize(.large)
            .font(.app(.callout, weight: .demiBold))
        }
        .padding(16)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func row(_ ok: Bool, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout))
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(ok ? AppColor.good : .secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .animation(.smooth, value: ok)
    }
}

/// Reads the diagnostic report (read only) and offers it as a file.
struct DiagnosticsExportButton: View {
    @Environment(AppModel.self) private var model
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    @State private var reading = false

    var body: some View {
        Button(reading ? String(localized: "Reading …") : String(localized: "Export diagnostics …"), systemImage: "stethoscope") {
            reading = true
            Task {
                document = await model.makeDiagnostics()
                reading = false
                exporting = document != nil
            }
        }
        .prominentButton()
        .disabled(!model.isReady || reading)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: document?.fileName) { _ in }
    }
}

/// Replaces the controls for earbuds that do not answer like Flycc earbuds: chip, explanation, diagnostics export.
struct UnsupportedCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(model.session.chip.map { String(localized: "\($0.shortName) is not supported yet") } ?? String(localized: "Chip not readable"))
                    .font(.app(.headline, weight: .demiBold))
            } icon: {
                Image(systemName: "eye.fill").foregroundStyle(.secondary)
            }
            Text("These earbuds do not respond like Flycc earbuds. FlyEQ sends them no settings. A diagnostics export (read only) and a GitHub issue help to add support for them.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                #if os(macOS)
                Button("Export diagnostics …", systemImage: "stethoscope") {
                    MenuBarController.shared?.exportDiagnostics()
                }
                .prominentButton()
                #else
                FunctionTestButton()
                #endif
                Button { openURL(AppLinks.contributing) } label: {
                    Image(systemName: "book").accessibilityLabel("Guide")
                }
                .glassButton()
                #if os(macOS)
                .help("Guide on GitHub")
                #endif
            }
            .font(.app(.callout, weight: .demiBold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
