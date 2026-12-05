import RaceKit
import SwiftUI

/// Where to report earbuds that are not supported yet (diagnostics export, captures).
enum AppLinks {
    static let repo = URL(string: "https://github.com/janhurn9400/FlyEQ")!
    static let newIssue = URL(string: "https://github.com/janhurn9400/FlyEQ/issues/new")!
    static let contributing = URL(string: "https://github.com/janhurn9400/FlyEQ/blob/main/CONTRIBUTING.md")!
}

/// First launch: welcome, look (Standard or Aura), then connect the earbuds and show what FlyEQ can do with
/// their chip. Unsupported earbuds get the way to a diagnostics export instead.
struct SetupView: View {
    static let doneKey = "setup.done"
    /// Debug: `-showSetup` shows the setup even after it was finished.
    #if DEBUG
    nonisolated(unsafe) static var forced = ProcessInfo.processInfo.arguments.contains("-showSetup")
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

    enum Step: Int, CaseIterable { case welcome, look, earbuds }

    private var auraTheme: PresetTheme? {
        style == .aura ? AppStyle.auraTheme(index: auraIndex, custom: auraCustom) : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch step {
                case .welcome: welcome.transition(.page)
                case .look: look.transition(.page)
                case .earbuds: earbuds.transition(.page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(28)
        .background { background }
        .animation(.smooth(duration: 0.45), value: step)
        .animation(.smooth, value: style)
        #if os(macOS)
        .frame(width: 520, height: 620)
        #endif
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
            AppMark()
                .frame(width: 112, height: 112)
                .shadow(color: Color(red: 0.4, green: 0.45, blue: 1).opacity(0.55), radius: 30)
            VStack(spacing: 6) {
                Text("Willkommen bei FlyEQ")
                    .font(.app(.largeTitle, weight: .bold))
                Text("Akku, Noise Control und ein frei einstellbarer EQ für Earbuds mit Airoha-Chip (AB157x).")
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                point("lock.shield", String(localized: "FlyEQ sendet nur geprüfte Einstellungs-Befehle. Firmware und Flash-Speicher bleiben unberührt."))
                point("antenna.radiowaves.left.and.right", String(localized: "Die Earbuds bleiben normal als Kopfhörer verbunden; FlyEQ nutzt zusätzlich einen Steuerkanal."))
            }
            .frame(maxWidth: 400)
            Spacer()
        }
        .padding(.horizontal, 8)
    }

    private var look: some View {
        VStack(spacing: 22) {
            title(String(localized: "Darstellung"), String(localized: "Wähle, wie FlyEQ aussieht. Das lässt sich später in den Einstellungen ändern."))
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
            Picker("Modus", selection: $mode) {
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
                Text("FlyEQ startet unauffällig in der Menüleiste, sobald du dich am Mac anmeldest.")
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
                title(String(localized: "Earbuds verbinden"), String(localized: "FlyEQ erkennt den Chip deiner Earbuds und zeigt, was damit möglich ist."))
                EarbudsCheck()
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    // MARK: Pieces

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Zurück") { step = Step(rawValue: step.rawValue - 1) ?? .welcome }
                    .glassButton()
                    .oneLine()
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Circle().fill(.primary.opacity(s == step ? 0.8 : 0.25)).frame(width: 6, height: 6)
                }
            }
            Spacer()
            Button(nextTitle) {
                if let next = Step(rawValue: step.rawValue + 1) { step = next } else { onDone() }
            }
            .buttonStyle(.glassProminent)
            .oneLine()
        }
        .controlSize(.large)
        .font(.app(.body, weight: .demiBold))
        .padding(.top, 12)
    }

    private var nextTitle: String {
        switch step {
        case .welcome: String(localized: "Los geht's")
        case .look: String(localized: "Weiter")
        case .earbuds: model.isReady ? String(localized: "Fertig") : String(localized: "Später verbinden")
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
                Text(s == .aura ? String(localized: "Glas mit Farbschein") : String(localized: "Natives Aussehen, hell oder dunkel"))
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
                .strokeBorder(AngularGradient(colors: colors, center: .center, angle: .degrees(turn * 360)), lineWidth: 2.5)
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
    }

    private var status: some View {
        HStack(spacing: 14) {
            Image(systemName: "earbuds")
                .font(.system(size: 26))
                .foregroundStyle(model.isReady ? AppColor.accent : .secondary)
                .symbolEffect(.pulse, isActive: !model.isReady)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isReady ? model.deviceName : model.statusText)
                    .font(.app(.headline, weight: .demiBold))
                    .lineLimit(1)
                if model.isReady {
                    Text(chipLine).font(.app(.callout)).foregroundStyle(.secondary).lineLimit(1)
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
        return model.session.chipUnknown ? String(localized: "Chip nicht lesbar") : String(localized: "Chip wird gelesen …")
    }

    @ViewBuilder
    private var badge: some View {
        switch model.session.writeAccess {
        case .verified: Label("Unterstützt", systemImage: "checkmark.seal.fill").foregroundStyle(AppColor.good)
        case .experimental: Label("Experimentell", systemImage: "flask.fill").foregroundStyle(AppColor.warn)
        case .readOnly: Label("Nur lesen", systemImage: "eye.fill").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func features(_ chip: ChipInfo) -> some View {
        switch model.session.writeAccess {
        case .verified:
            VStack(alignment: .leading, spacing: 8) {
                row(true, String(localized: "Akku links, rechts und Case"))
                row(true, String(localized: "Noise Control: Aus, ANC, Transparenz, Adaptiv"))
                row(true, String(localized: "EQ-Presets und eigener EQ"))
                row(true, String(localized: "Weitere Einstellungen (Ohrerkennung, Gaming-Modus …)"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .experimental:
            VStack(alignment: .leading, spacing: 10) {
                Text("\(chip.shortName) spricht denselben Steuerkanal wie die getesteten Earbuds, ist aber selbst noch nicht getestet. FlyEQ liest jede Änderung zurück und meldet, was nicht übernommen wurde.")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                contribute
            }
        case .readOnly:
            unsupported(chip)
        }
    }

    private func unsupported(_ chip: ChipInfo?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chip.map { String(localized: "\($0.shortName) wird noch nicht unterstützt.") } ?? String(localized: "Der Chip dieser Earbuds ließ sich nicht lesen."))
                .font(.app(.headline, weight: .demiBold))
            Text("FlyEQ zeigt nur an und sendet keine Einstellungen. Du kannst helfen, deine Earbuds freizuschalten:")
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            contribute
        }
    }

    /// The offer to run the function test, and the way to a report and an issue on GitHub.
    private var contribute: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Magst du helfen?", systemImage: "hands.sparkles")
                .font(.app(.headline, weight: .demiBold))
            Text(model.session.writeAccess == .experimental
                 ? String(localized: "Ein kurzer Testdurchlauf (etwa 3 Minuten) zeigt, welche Funktionen auf diesen Earbuds wirklich gehen. Du startest jeden Schritt selbst und tippst nur an, was du hörst.")
                 : String(localized: "Ein kurzer Testdurchlauf beobachtet, was diese Earbuds melden. FlyEQ sendet ihnen dabei nichts, du tippst nur an, was passiert."))
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            FunctionTestButton()
                .controlSize(.large)
                .font(.app(.callout, weight: .demiBold))
            Text("Am Ende speicherst du einen Bericht und hängst ihn an ein GitHub-Issue. Es wird nichts automatisch gesendet.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { openURL(AppLinks.newIssue) } label: {
                    Label("Issue öffnen", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                }
                Button { openURL(AppLinks.contributing) } label: {
                    Label("Anleitung", systemImage: "book").oneLine().frame(maxWidth: .infinity)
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
        }
    }
}

/// Reads the diagnostic report (read only) and offers it as a file.
struct DiagnosticsExportButton: View {
    @Environment(AppModel.self) private var model
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    @State private var reading = false

    var body: some View {
        Button(reading ? String(localized: "Wird gelesen …") : String(localized: "Diagnose exportieren …"), systemImage: "stethoscope") {
            reading = true
            Task {
                document = await model.makeDiagnostics()
                reading = false
                exporting = document != nil
            }
        }
        .buttonStyle(.glassProminent)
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
                Text(model.session.chip.map { String(localized: "\($0.shortName) wird noch nicht unterstützt") } ?? String(localized: "Chip nicht lesbar"))
                    .font(.app(.headline, weight: .demiBold))
            } icon: {
                Image(systemName: "eye.fill").foregroundStyle(.secondary)
            }
            Text("Diese Earbuds antworten nicht wie Flycc-Earbuds. FlyEQ sendet ihnen keine Einstellungen. Mit einem Diagnose-Export (nur lesen) und einem GitHub-Issue hilfst du, sie freizuschalten.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                #if os(macOS)
                Button("Diagnose exportieren …", systemImage: "stethoscope") {
                    MenuBarController.shared?.exportDiagnostics()
                }
                .buttonStyle(.glassProminent)
                #else
                FunctionTestButton()
                #endif
                Button { openURL(AppLinks.contributing) } label: {
                    Image(systemName: "book").accessibilityLabel("Anleitung")
                }
                .glassButton()
                #if os(macOS)
                .help("Anleitung auf GitHub")
                #endif
            }
            .font(.app(.callout, weight: .demiBold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
