import Combine
import NaturalLanguage
import RaceKit
import SwiftUI

/// FlyEQ's signature feature: shape an EQ in plain language. Opened from the EQ editor — as **"Describe your sound"**
/// for a fresh (flat) EQ, or **"Describe a change"** for one that already has a curve.
///
/// It reads like Apple Music lyrics. You type the wish **huge and free** in the window (no boxed field), each letter
/// easing in; a moderate glass button appears; on "Tune it" the sentence stays exactly where it is while a glass card
/// **materialises around it**, the recognised words light up word by word, and the concrete changes cascade in below.
/// No curve — most people don't read one.
///
/// Recognition is lexicon-first with an optional on-device-model gap-filler (`EQTunerService`); applying reuses the
/// normal custom-EQ path (`AppModel.updateCustom` → `0x0E03`), so no new RACE command is introduced.
struct DescribeEQView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: UUID
    /// On the Mac the view lives in its own window (not a sheet), so closing goes through this instead of `dismiss`.
    var onClose: (() -> Void)? = nil
    /// A wish on another base became a new EQ: whoever shows the editor switches to it.
    var onCreated: ((UUID) -> Void)? = nil
    /// An earlier change to word differently: it is replaced instead of adding another one.
    var rewording: EQChange? = nil
    /// Applied to the open EQ (the Mac shows it again, with the undo button).
    var onApplied: (() -> Void)? = nil

    @State private var text = ""
    /// The exact text that was interpreted, so the spans line up even if the field is edited afterwards.
    @State private var interpreted = ""
    @State private var result: TunerResult?
    @State private var running = false
    @State private var base: EQPreset? = .slEQ
    /// The EQ was still flat when this opened → "build" wording and the suggestion replaces the curve (not adds to it).
    @State private var startedFlat = true
    /// 0 → 1 reading sweep across the wish (drives the karaoke `TextRenderer`).
    @State private var sweep: Double = 0
    /// Flips true after the sweep, so the concept lines cascade in like lyrics.
    @State private var resultShown = false
    /// The aura "breathes": blooms during the reading sweep, then settles. 1 = resting.
    @State private var auraPulse: Double = 1
    /// Haptic triggers (iPhone Taptic / Mac trackpad): bumped on submit and on apply.
    @State private var tappedCreate = 0
    @State private var applied = 0
    /// Playing the suggested curve live on the buds (RAM) so the user can hear it before committing.
    @State private var previewing = false
    /// Iterative strength dial on the result: 1.0 = the suggestion as-is, lower = gentler, higher = stronger.
    @State private var strength: Double = 1
    /// The result explanations follow the language of the wish, not the app locale: a German wish is explained in German.
    @State private var wishDE = false
    /// First run of the feature shows a short, lyric-style introduction before the composer.
    @State private var showIntro = false
    /// 0 → 1 reading sweep for the intro headline (same `KaraokeReveal` as the result).
    @State private var introSweep: Double = 0
    /// Flips true to cascade the intro's value lines + button in (staggered `LyricLine`).
    @State private var introShown = false
    private static let introSeenKey = "describe.introSeen.v1"
    @State private var focused = false

    private var eq: CustomEQ? { model.customEQ(id) }
    private var theme: PresetTheme { PresetTheme.at(eq?.effectiveTheme ?? 0) }
    private var showingResult: Bool {
        guard let i = result?.intent else { return false }
        return !i.edits.isEmpty || !i.holds.isEmpty
    }
    private var hasWish: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var wishFont: Font { .app(.largeTitle, weight: .bold) }
    private var buttonTitle: String {
        running ? String(localized: "Listening…") : (startedFlat ? String(localized: "Create it") : String(localized: "Tune it"))
    }

    /// The aura drifts toward the character of the wish: warm for added low end (or tamed treble), cool the other way.
    private var wishTint: Color? {
        guard let edits = result?.intent.edits, !edits.isEmpty else { return nil }
        var warm = 0.0
        for edit in edits {
            let s = edit.direction == .boost ? 1.0 : -1.0
            if edit.target.centerHz <= 300 { warm += s } else if edit.target.centerHz >= 4000 { warm -= s }
        }
        if warm > 0.5 { return .orange }
        if warm < -0.5 { return .blue }
        return nil
    }

    private var auraBackground: some View {
        ZStack {
            GlassAuraBackground(theme: theme, intensity: auraPulse)
            if let tint = wishTint {
                RadialGradient(colors: [tint.opacity(0.22), .clear], center: .center, startRadius: 2, endRadius: 560)
                    .opacity(showingResult ? 1 : 0)
                    .blendMode(.plusLighter)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.9), value: showingResult)
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private let buildExamples = [
        "warm and punchy, but keep the vocals clear",
        "mehr Bass, aber die Stimmen sollen klar bleiben",
        "crisp and detailed without harsh highs",
        "fuller low end, softer treble",
    ]
    private let editExamples = [
        "die Vocals sind mir zu schrill, vor allem das S",
        "etwas mehr Bass",
        "klingt zu dumpf",
        "mehr Details in den Höhen",
    ]
    private var examples: [String] { startedFlat ? buildExamples : editExamples }

    var body: some View {
        Group {
            // The system's blur replace: a plain cross-fade shows the two headlines on top of each other.
            if showIntro { introView.transition(.blurReplace) } else { mainStack.transition(.blurReplace) }
        }
        #if os(iOS)
        .presentationBackground { auraBackground }
        .presentationDragIndicator(.visible)
        #endif
        .animation(.smooth(duration: 0.45), value: showingResult)
        .animation(.smooth, value: running)
        // For the whole page: the note about filling in next to the bass peak comes and goes with the strength.
        .animation(.smooth, value: strength)
        .animation(.smooth(duration: 0.6), value: showIntro)
        .sensoryFeedback(.impact(weight: .medium), trigger: tappedCreate)
        .sensoryFeedback(.success, trigger: applied)
        #if os(macOS)
        .frame(width: 520, height: 660)
        #endif
        .background { auraBackground }
        // Mac: another profile was chosen in the menu, this EQ is not in it.
        .onChange(of: model.currentProfileID) { close() }
        .onDisappear { stopPreview() }   // leaving without applying restores the sound that was playing
        .onAppear {
            if let eq {
                startedFlat = eq.bands.allSatisfy { $0.gain == 0 }
                base = eq.base
            }
            if let rewording {
                text = rewording.text
                startedFlat = false
                focused = true
                return   // no introduction in between
            }
            // Normally once per install; a settings toggle lets fans replay it on every open.
            let always = UserDefaults.standard.bool(forKey: "describe.alwaysShowIntro")
            if !always && UserDefaults.standard.bool(forKey: Self.introSeenKey) {
                focused = true
            } else {
                showIntro = true
                runIntro()
            }
        }
    }

    private var mainStack: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geo in
                ScrollView {
                    Group {
                        if showingResult {
                            resultCard
                        } else {
                            composeContent.transition(.blurReplace)
                        }
                    }
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    // MARK: First-run introduction (lyric-style, shown once)

    /// A short, high-quality welcome the first time the feature is opened: the aura blooms in, the headline reads in
    /// like Apple Music lyrics, and the value lines cascade. Reusable pieces: `auraBackground`, `KaraokeReveal`, `LyricLine`.
    private var introView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button("Done") { close() }.glassButton()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "sparkles")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .modifier(LyricLine(shown: introShown, index: 0, reduce: reduceMotion))

                Text(startedFlat ? "Describe your sound." : "Describe a change.")
                    .font(.app(.largeTitle, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textRenderer(KaraokeReveal(progress: reduceMotion ? 1 : introSweep))

                VStack(alignment: .leading, spacing: 16) {
                    introBullet("text.bubble", "Say it in your own words — no sliders, no numbers.", 1)
                    introBullet("waveform", "FlyEQ turns it into a precise EQ, live on your earbuds.", 2)
                    introBullet("globe", "English or German — however it comes to mind.", 3)
                }
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 0)

            Button { beginFromIntro() } label: {
                Label(startedFlat ? "Describe your sound" : "Describe a change", systemImage: "arrow.forward")
                    .font(.app(.title3, weight: .demiBold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .prominentButton()
            .controlSize(.large)
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .modifier(LyricLine(shown: introShown, index: 4, reduce: reduceMotion))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func introBullet(_ symbol: String, _ copy: LocalizedStringKey, _ index: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, alignment: .center)
            Text(copy)
                .font(.app(.title3))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LyricLine(shown: introShown, index: index, reduce: reduceMotion))
    }

    /// Aura blooms in from nothing, then the headline reads in and the lines cascade (fade only under Reduce Motion).
    private func runIntro() {
        introSweep = 0
        introShown = false
        auraPulse = 0
        withAnimation(.easeOut(duration: 1.4)) { auraPulse = 1.25 }
        if reduceMotion {
            introSweep = 1
            introShown = true
            return
        }
        withAnimation(.easeInOut(duration: 1.6)) { introSweep = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation { introShown = true }
        }
    }

    private func beginFromIntro() {
        UserDefaults.standard.set(true, forKey: Self.introSeenKey)
        tappedCreate += 1
        withAnimation(.smooth(duration: 0.6)) {
            showIntro = false
            auraPulse = 1
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.35))
            focused = true
        }
    }

    // MARK: Header (the brand moment)

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(startedFlat ? "Describe your sound" : "Describe a change")
                    .font(.app(.title3, weight: .demiBold))
                Text(startedFlat ? "Say what you want — we'll tune it." : "Say what to change — in plain words.")
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { close() }.glassButton()
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    // MARK: Compose — a spacious, vertically centred "wow" moment (centring handled by the body)

    private var composeContent: some View {
        VStack(spacing: 30) {
            LyricComposer(text: $text, focused: $focused, font: wishFont)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 20) {
                // Always in the layout (so the wish above never shifts); just fades in once there's something to tune.
                Button { run() } label: {
                    Label(buttonTitle, systemImage: "wand.and.stars")
                        .contentTransition(.numericText())
                        .font(.app(.title3, weight: .demiBold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .glassButton()
                .controlSize(.large)
                .disabled(!hasWish || running)
                .opacity(hasWish ? 1 : 0)
                .allowsHitTesting(hasWish)
                if let result {
                    if let target = result.intent.asksDirection { directionQuestion(target) } else { limitationLine(result) }
                }
                if startedFlat { baseRow }
                ExampleCarousel(examples: examples) { text = $0; run() }
                    .opacity(hasWish ? 0.4 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.smooth, value: hasWish)
    }

    // MARK: Result — the wish, lit up, in a card that materialised around it

    @ViewBuilder private var resultCard: some View {
        if let result, showingResult {
            VStack(alignment: .leading, spacing: 20) {
                Text(annotatedWish(interpreted, result.intent))
                    .font(wishFont)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textRenderer(KaraokeReveal(progress: reduceMotion ? 1 : sweep))

                VStack(alignment: .leading, spacing: 14) {
                    if let named = model.namedBase(result.intent) { namedBaseRow(named, result) }
                    ForEach(Array(result.intent.edits.enumerated()), id: \.offset) { i, edit in
                        lyricRow(edit, index: i)
                    }
                    ForEach(Array(result.intent.holds.enumerated()), id: \.offset) { i, hold in
                        holdRow(hold, index: result.intent.edits.count + i)
                    }
                }

                actions(result)
                    .modifier(LyricLine(shown: resultShown,
                                        index: result.intent.edits.count + result.intent.holds.count,
                                        reduce: reduceMotion))
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { Color.clear.appGlass(.regular, in: RoundedRectangle(cornerRadius: 26)) }
            .transition(.blurReplace)
        }
    }

    /// A discreet "Based on …" line instead of a boxed settings card.
    private var baseRow: some View {
        HStack(spacing: 6) {
            Text("Based on").font(.app(.subheadline)).foregroundStyle(.secondary)
            Menu {
                Picker("Based on", selection: $base) {
                    ForEach(model.availablePresets) { preset in
                        Label(model.presetName(preset), systemImage: preset.symbol).tag(Optional(preset))
                    }
                    Divider()
                    Label("No base (Flat)", systemImage: "minus").tag(EQPreset?.none)
                }
            } label: {
                HStack(spacing: 3) {
                    Text(base.map { model.presetName($0) } ?? String(localized: "No base"))
                        .font(.app(.subheadline, weight: .demiBold))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Color.accentColor)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }

    private func actions(_ r: TunerResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if r.engine == .onDevice {
                Label(wishDE ? "Vom lokalen KI-Modell gedeutet — bitte prüfen, ob es passt."
                             : "Interpreted by on-device AI — please check it matches.", systemImage: "sparkles")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            if previewEQ(r)?.changes?.changes.contains(where: { $0.text == interpreted && $0.fill != nil }) == true {
                Label(wishDE ? "Füllt zuerst neben der Bassspitze auf, damit es möglichst laut bleibt."
                             : "Fills in next to the bass peak first, so it stays as loud as it can.", systemImage: "speaker.wave.2")
                    .font(.app(.caption)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Iteratively dial the whole suggestion gentler or stronger, instead of re-describing from scratch.
            if !r.intent.suggestedBands.isEmpty {
                // Without an action the stepper greys that side out by itself.
                Stepper(onIncrement: strength >= 1.69 ? nil : { nudge(r, 1.25) },
                        onDecrement: strength <= 0.41 ? nil : { nudge(r, 0.8) }) {
                    HStack(spacing: 8) {
                        Text(wishDE ? "Stärke" : "Strength").font(.app(.subheadline)).foregroundStyle(.secondary)
                        Text("\(Int((strength * 100).rounded())) %")
                            .font(.app(.subheadline, weight: .demiBold)).monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                            .contentTransition(.numericText(value: strength))
                    }
                }
                .sensoryFeedback(.selection, trigger: strength)
            }
            // Hear it on the buds before committing: toggles the suggested curve against the current sound (RAM only).
            if model.canWrite, previewEQ(r) != nil {
                Button { togglePreview(r) } label: {
                    Label {
                        Text(previewing ? (wishDE ? "Vorschau stoppen" : "Stop preview")
                                        : (wishDE ? "Anhören" : "Preview on earbuds"))
                            .contentTransition(.numericText())
                    } icon: {
                        Image(systemName: previewing ? "stop.fill" : "play.fill").contentTransition(.symbolEffect(.replace))
                    }
                    .animation(.smooth, value: previewing)
                    .frame(maxWidth: .infinity).oneLine()
                }
                .glassButton()
            }
            HStack(spacing: 10) {
                Button { startOver() } label: {
                    Label(wishDE ? "Wunsch ändern" : "Edit wish", systemImage: "pencil").oneLine()
                }
                .glassButton()
                Button { apply(r) } label: {
                    Label(startedFlat || makesNew(r) ? (wishDE ? "EQ erstellen" : "Create this EQ")
                                      : (wishDE ? "Anwenden" : "Apply change"), systemImage: "checkmark").oneLine()
                }
                .prominentButton()
                .disabled(makesNew(r) && !model.canAddEQ)
            }
        }
    }

    /// The base this suggestion plays on: the one named in the wish, else the chosen (or the EQ's own) one.
    private func usedBase(_ r: TunerResult) -> EQPreset? {
        switch model.namedBase(r.intent) {
        case .preset(let p) where !startedFlat: p
        case .flat where !startedFlat: nil
        default: base
        }
    }

    /// The wish names another base than the open EQ's: that is a new sound, so it becomes an EQ of its own instead of
    /// replacing the curve the user made.
    private func makesNew(_ r: TunerResult) -> Bool { !startedFlat && usedBase(r) != eq?.base }

    /// The EQ with this suggestion, not stored: for the live preview and the apply step. Only the suggestion is scaled
    /// by the strength dial, never the existing curve; a full EQ (10 bands) is fitted again.
    private func previewEQ(_ r: TunerResult) -> CustomEQ? {
        guard let eq, !r.intent.edits.isEmpty else { return nil }
        let change = EQChange(text: interpreted, german: wishDE, edits: r.intent.edits, strength: strength)
        var new = makesNew(r) ? CustomEQ.new(named: describeName(), base: usedBase(r)) : eq
        new.base = usedBase(r)
        new.updateChanges(room: model.bassRoom(base: new.base)) { list in
            if !makesNew(r), let rewording, let i = list.firstIndex(where: { $0.id == rewording.id }) {
                list[i] = change
            } else {
                list.append(change)
            }
        }
        return new
    }

    /// Dials the whole suggestion gentler (× 0.8) or stronger (× 1.25); re-sends the live preview if one is running.
    private func nudge(_ r: TunerResult, _ factor: Double) {
        strength = min(1.7, max(0.4, strength * factor))
        if previewing, let p = previewEQ(r) { model.previewTunerLive(p) }
    }

    private func togglePreview(_ r: TunerResult) {
        if previewing {
            stopPreview()
        } else if let p = previewEQ(r), !model.isBusyWithEarbuds {  // not over a running test
            model.previewTunerLive(p)   // approved 0x0E03 live path, RAM only
            previewing = true
        }
    }

    /// Stops a running preview and plays again whatever was active before it.
    private func stopPreview() {
        guard previewing else { return }
        model.stopPreview()
        previewing = false
    }

    /// The wish names what should change, not which way: one tap answers it.
    private func directionQuestion(_ target: EQTuner.Target) -> some View {
        let name = targetLabel(target)
        return VStack(alignment: .leading, spacing: 12) {
            Label(wishDE ? "\(name): mehr oder weniger?" : "\(name.prefix(1).uppercased() + name.dropFirst()): more or less?",
                  systemImage: "questionmark.circle")
                .font(.app(.subheadline)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { run(assuming: .boost) } label: {
                    Label(wishDE ? "Mehr" : "More", systemImage: "arrow.up").frame(maxWidth: .infinity).oneLine()
                }
                Button { run(assuming: .reduce) } label: {
                    Label(wishDE ? "Weniger" : "Less", systemImage: "arrow.down").frame(maxWidth: .infinity).oneLine()
                }
            }
            .glassButton()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.blurReplace)
    }

    /// Nothing to apply (a limitation or an unclear wish): one honest line so they can rephrase.
    private func limitationLine(_ r: TunerResult) -> some View {
        var m = EQTunerCopy.limitation(r.intent.limitation, de: wishDE)
        // Only a base was named: say that it was understood and what is missing.
        if r.intent.limitation == nil, let named = model.namedBase(r.intent) {
            let title = baseTitle(named)
            m = (wishDE ? "\(title). Was soll sich daran ändern?" : "\(title). What should change about it?", "questionmark.circle")
        }
        return Label(m.text, systemImage: m.icon)
            .font(.app(.subheadline)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
    }

    private func baseTitle(_ named: AppModel.NamedBase) -> String {
        switch named {
        case .preset(let p): wishDE ? "Basis: \(model.presetName(p))" : "Based on \(model.presetName(p))"
        case .flat: wishDE ? "Basis: Flat" : "Based on Flat"
        case .unavailable(let name): wishDE ? "„\(name)“ gibt es auf deinen Earbuds nicht" : "Your earbuds don't have “\(name)”"
        }
    }

    /// The base named in the wish, above the changes made on it.
    private func namedBaseRow(_ named: AppModel.NamedBase, _ r: TunerResult) -> some View {
        let missing = if case .unavailable = named { true } else { false }
        let current = base.map { model.presetName($0) } ?? "Flat"
        let detail: String? = if missing {
            wishDE ? "Basis bleibt \(current)" : "The base stays \(current)"
        } else if makesNew(r) {
            model.canAddEQ
                ? (wishDE ? "Wird ein neuer EQ, „\(eq?.name ?? "")“ bleibt unverändert" : "Becomes a new EQ, “\(eq?.name ?? "")” stays as it is")
                : (wishDE ? "Kein Platz für einen neuen EQ: lösche zuerst einen" : "No room for a new EQ: delete one first")
        } else { nil }
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: missing ? "exclamationmark.triangle" : "slider.horizontal.3")
                .font(.headline).fontWeight(.semibold)
                .foregroundStyle(missing ? Color.orange : Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(baseTitle(named)).font(.app(.title3, weight: .demiBold))
                if let detail { Text(detail).font(.app(.caption)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LyricLine(shown: resultShown, index: 0, reduce: reduceMotion))
    }

    /// One recognised change as a "lyric" line: direction icon + natural phrase, a quiet detail under it.
    private func lyricRow(_ edit: EQTuner.Edit, index: Int) -> some View {
        let reduce = edit.direction == .reduce
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: reduce ? "arrow.down" : "arrow.up")
                .font(.headline).fontWeight(.semibold)
                .foregroundStyle(reduce ? Color.orange : Color.accentColor)
                .symbolEffect(.bounce, value: resultShown)
            VStack(alignment: .leading, spacing: 2) {
                Text(EQTunerCopy.phrase(edit, de: wishDE))
                    .font(.app(.title3, weight: .demiBold))
                Text("\(edit.gentle ? (wishDE ? "sanft · " : "gentle · ") : "")\(wishDE ? "um" : "around") \(freqLabel(edit.target.centerHz))")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LyricLine(shown: resultShown, index: index, reduce: reduceMotion))
    }

    /// A target the user asked to keep as-is: an "=" marker and a quiet "stays" line, so they see the wish landed.
    private func holdRow(_ hold: EQTuner.Hold, index: Int) -> some View {
        let name = targetLabel(hold.target)
        let title = wishDE ? "\(name.prefix(1).uppercased() + name.dropFirst()) bleibt"
                           : "\(name.prefix(1).uppercased() + name.dropFirst()) stays"
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "equal")
                .font(.headline).fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .symbolEffect(.bounce, value: resultShown)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(.title3, weight: .demiBold))
                    .foregroundStyle(.secondary)
                Text(wishDE ? "bleibt wie es ist" : "kept as it is")
                    .font(.app(.caption)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LyricLine(shown: resultShown, index: index, reduce: reduceMotion))
    }

    private func freqLabel(_ hz: Double) -> String {
        hz >= 1000 ? String(format: "%.1f kHz", hz / 1000) : "\(Int(hz.rounded())) Hz"
    }

    /// Is the wish in German? Umlauts/ß or a common German word settle it cheaply; otherwise ask the system recogniser
    /// (which is unreliable on very short strings, hence the heuristic first).
    private func isGermanWish(_ s: String) -> Bool {
        let lower = s.lowercased()
        if lower.contains(where: { "äöüß".contains($0) }) { return true }
        let padded = " \(lower) "
        let deTokens = [" der ", " die ", " das ", " den ", " und ", " mehr ", " weniger ", " bitte ", " soll ",
                        " sollen ", " nicht ", " wie ", " mir ", " ich ", " etwas ", " bisschen ", " zu ", " mit ",
                        " aber ", " bleiben ", " bleiben ", " lass ", "höhen", "stimmen", "bässe", "wärme", "dünn",
                        "dumpf", "matsch", "dröhn", "nervt", "näsel", "fülle"]
        if deTokens.contains(where: { padded.contains($0) }) { return true }
        let r = NLLanguageRecognizer()
        r.processString(s)
        return r.dominantLanguage == .german
    }

    private func targetLabel(_ t: EQTuner.Target) -> String { EQTunerCopy.target(t, de: wishDE) }

    /// The wish as an attributed string: edits get their direction colour, holds a neutral grey, the rest stays plain.
    private func annotatedWish(_ input: String, _ intent: EQTuner.Intent) -> AttributedString {
        var s = AttributedString(input)
        s.foregroundColor = .primary
        let n = input.count
        func paint(_ span: EQTuner.Span?, _ color: Color) {
            guard let span else { return }
            let start = max(0, span.start)
            let end = min(n, span.start + span.length)
            guard start < end else { return }
            let lo = s.index(s.startIndex, offsetByCharacters: start)
            let hi = s.index(s.startIndex, offsetByCharacters: end)
            s[lo..<hi].foregroundColor = color
        }
        for edit in intent.edits {
            for span in edit.cues + [edit.span].compactMap({ $0 }) { paint(span, edit.direction == .reduce ? .orange : .accentColor) }
        }
        // Holds get a concrete neutral grey (a hierarchical `.secondary` doesn't render through the text renderer) —
        // clearly highlighted, but signalling "kept / unchanged" rather than a change.
        for hold in intent.holds { paint(hold.span, .primary.opacity(0.45)) }
        return s
    }

    // MARK: Run / apply

    /// `assuming`: the answer to "more or less?".
    private func run(assuming: EQTuner.Direction? = nil) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        focused = false
        running = true
        tappedCreate += 1               // a soft tap as it starts listening
        result = nil
        resultShown = false
        sweep = 0
        strength = 1                    // a fresh interpretation starts at the suggested strength
        interpreted = input
        wishDE = isGermanWish(input)   // explain in the language they typed
        withAnimation(.easeOut(duration: 0.5)) { auraPulse = 1.8 }   // the aura blooms
        Task {
            let r = await EQTunerService.interpret(input, presets: model.tunerPresetNames, assuming: assuming)
            await MainActor.run {
                result = r
                running = false
                if startedFlat {   // the "Based on" menu shows the named base too
                    switch model.namedBase(r.intent) {
                    case .preset(let p): base = p
                    case .flat: base = nil
                    default: break
                    }
                }
                TunerHistory.record(text: input, intent: r.intent)   // local-only log for the settings page
                guard !(r.intent.edits.isEmpty && r.intent.holds.isEmpty) else {
                    resultShown = true
                    withAnimation(.easeInOut(duration: 0.7)) { auraPulse = 1 }
                    return
                }
                if reduceMotion {
                    sweep = 1
                    resultShown = true
                    withAnimation(.easeInOut(duration: 0.7)) { auraPulse = 1.15 }
                } else {
                    let words = max(1, input.split(whereSeparator: { $0 == " " || $0 == "\n" }).count)
                    let dur = min(2.2, max(0.7, 0.13 * Double(words)))
                    withAnimation(.easeInOut(duration: dur)) { sweep = 1 }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(dur * 0.6))
                        resultShown = true
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(dur))
                        withAnimation(.easeInOut(duration: 0.9)) { auraPulse = 1.2 }   // settle, but still glowing
                    }
                }
            }
        }
    }

    private func startOver() {
        stopPreview()   // editing the wish: drop the old suggestion's preview
        strength = 1
        withAnimation(.smooth) {
            result = nil
            resultShown = false
            sweep = 0
            auraPulse = 1
        }
        focused = true
    }

    private func apply(_ r: TunerResult) {
        guard let before = eq else { return }
        guard var new = previewEQ(r) else { return close() }   // only things to keep: nothing changes
        if makesNew(r) {
            new.described = true
            guard let id = model.addDescribed(new) else { return }
            previewing = false
            applied += 1
            onCreated?(id)
            close()
            return
        }
        model.endPreview()   // the preview curve is what we're committing; let updateCustom own the live send now
        previewing = false   // so onDisappear doesn't restore the old sound over the one we just applied
        // A fresh EQ built from a description carries the feature's name and a ✨ in the list, so it stands out as
        // one the user spoke into being rather than a generic "My EQ N".
        if startedFlat {
            new.name = describeName()
            new.described = true
        }
        applied += 1              // success tap
        model.updateCustom(new)   // stores and, while active, sends live via the approved 0x0E03 path
        model.offerUndoDescribed(String(localized: "“\(new.name)” changed"), before)
        onApplied?()
        close()
    }

    /// "Describe your sound", numbered if the user already made one, never clashing with another EQ.
    private func describeName() -> String {
        let taken = Set(model.customEQs.filter { $0.id != id }.map(\.name))
        let base = String(localized: "Describe your sound")
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains(String(localized: "Describe your sound \(n)")) { n += 1 }
        return String(localized: "Describe your sound \(n)")
    }
}

// MARK: - Immersive composer

/// The immersive input (iPhone and Mac): the wish written huge across the window (no boxed field), each letter easing
/// in as it's typed, like Apple Music lyrics. A text field with invisible letters behind it (`WishField`) does the
/// typing, editing and the caret; the visible letters are drawn by us so we can animate them, with the field's lines.
struct LyricComposer: View {
    @Binding var text: String
    @Binding var focused: Bool
    var font: Font
    var label = String(localized: "Your wish")
    /// `text` with the field's own line breaks.
    @State private var wrapped = ""
    /// How many of the newest letters are still on their way in.
    @State private var arriving: Double = 0
    @State private var lastCount = 0

    var body: some View {
        WishField(text: $text, wrapped: $wrapped, focused: $focused, label: label)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Just start typing…")
                        .font(font).foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                } else {
                    Text(wrapped)
                        .font(font)
                        .lineSpacing(WishField.lineSpacing)
                        .foregroundStyle(.primary)
                        .fixedSize()   // the lines are given, never broken again
                        .textRenderer(LiveType(arriving: arriving))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: text) { _, new in
                let added = new.count - lastCount
                lastCount = new.count
                arriving = Double(max(0, added))   // backspace: no entrance
                if added > 0 { withAnimation(.smooth(duration: 0.3)) { arriving = 0 } }
            }
            .onAppear { lastCount = text.count }
    }
}

/// Per-letter live reveal: the newest letters ease in (fade + rise + de-blur); earlier ones are fully drawn.
private struct LiveType: TextRenderer, Animatable {
    var arriving: Double
    var animatableData: Double {
        get { arriving }
        set { arriving = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let glyphs = layout.flatMap { line in line.flatMap { run in run } }
        for (i, glyph) in glyphs.enumerated() {
            let r = min(max(Double(glyphs.count) - arriving - Double(i), 0), 1)
            var layer = context
            layer.opacity = r
            if r < 1 { layer.addFilter(.blur(radius: (1 - r) * 4)) }
            // Spring-ish landing: the glyph grows into place with a tiny overshoot, scaled around its own centre.
            let s = 0.7 + 0.3 * r + 0.12 * sin(r * .pi)
            let b = glyph.typographicBounds.rect
            layer.translateBy(x: b.midX, y: b.midY)
            layer.scaleBy(x: s, y: s)
            layer.translateBy(x: -b.midX, y: -b.midY)
            layer.translateBy(x: 0, y: (1 - r) * 10)
            layer.draw(glyph)
        }
    }
}

/// Apple-Music-lyrics word-by-word reveal on submit: a reading sweep runs across the text; each glyph goes from dim,
/// blurred and slightly low to bright and sharp as the front passes it. Driven by `progress` (0…1).
private struct KaraokeReveal: TextRenderer, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    private let window = 0.28

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let glyphs = layout.flatMap { line in line.flatMap { run in run } }
        let count = glyphs.count
        guard count > 0 else { return }
        // The reading front runs a little past the end, so the final glyph fully lands (no freeze on the last word).
        let front = progress * (1 + window)
        for (i, glyph) in glyphs.enumerated() {
            let position = count > 1 ? Double(i) / Double(count - 1) : 0
            let reveal = min(max((front - position) / window, 0), 1)
            var layer = context
            layer.opacity = 0.2 + 0.8 * reveal
            // A soft light travels with the reading front (the "Sing" glow).
            let glow = max(0, 1 - abs(front - position) / (window * 1.6))
            if glow > 0.02 { layer.addFilter(.shadow(color: .white.opacity(0.7 * glow), radius: 7 * glow)) }
            if reveal < 1 { layer.addFilter(.blur(radius: (1 - reveal) * 5)) }
            // Spring-ish landing, scaled around the glyph's own centre.
            let s = 0.82 + 0.18 * reveal + 0.1 * sin(reveal * .pi)
            let b = glyph.typographicBounds.rect
            layer.translateBy(x: b.midX, y: b.midY)
            layer.scaleBy(x: s, y: s)
            layer.translateBy(x: -b.midX, y: -b.midY)
            layer.translateBy(x: 0, y: (1 - reveal) * 8)
            layer.draw(glyph)
        }
    }
}

// MARK: - Cycling examples (no pill, system blur replace)

/// Example wishes that rotate one at a time with the system's blur replace — a hint, not a boxed list. Tap to use one.
struct ExampleCarousel: View {
    let examples: [String]
    /// Nil: only the line, for a place that is a button itself.
    var onPick: ((String) -> Void)?
    @State private var i = 0
    private let timer = Timer.publish(every: 3.4, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let onPick { Button { onPick(examples[i]) } label: { line }.buttonStyle(.plain) } else { line }
        }
        .onReceive(timer) { _ in
            guard examples.count > 1 else { return }
            withAnimation(.smooth(duration: 0.5)) { i = (i + 1) % examples.count }
        }
    }

    private var line: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").font(.body).foregroundStyle(.tertiary)
            Text(examples.isEmpty ? "" : examples[i])
                .font(.app(.title3))
                .foregroundStyle(.secondary)
                .id(i)
                .transition(.blurReplace)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

// MARK: - Shared reveal + copy

/// A staged "materialize" reveal for a row or block: fade in, rise and un-blur with a spring (fade only under Reduce Motion).
private struct LyricLine: ViewModifier {
    let shown: Bool
    var index: Int = 0
    var reduce = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduce ? 0 : 9)
            .scaleEffect(shown || reduce ? 1 : 0.92, anchor: .leading)
            .offset(y: shown || reduce ? 0 : 6)
            .animation(reduce ? .easeOut(duration: 0.25)
                              : .smooth(duration: 0.55).delay(Double(index) * 0.09), value: shown)
    }
}

/// Shared user-facing copy for the Tuner, so the test bench and the real feature read the same.
enum EQTunerCopy {
    /// Target label in the wish's language (the English labels live in RaceKit; German stays in the app).
    static func target(_ t: EQTuner.Target, de: Bool) -> String {
        guard de else { return t.label }
        switch t {
        case .sibilance: return "Zischlaute (S)"
        case .presence: return "Stimmen / Präsenz"
        case .harsh: return "Schärfe"
        case .nasal: return "Näseln"
        case .boxy: return "Topfigkeit"
        case .mud: return "Matsch"
        case .boom: return "Dröhnen"
        case .bass: return "Bass"
        case .air: return "Höhen / Luft"
        case .warmth: return "Wärme"
        }
    }

    /// One change in words: "A bit more bass".
    static func phrase(_ edit: EQTuner.Edit, de: Bool) -> String {
        let reduce = edit.direction == .reduce
        let way = de ? (reduce ? "weniger" : "mehr") : (reduce ? "less" : "more")
        let amount = switch edit.intensity {
        case .tiny: de ? "Einen Hauch \(way)" : "A touch \(way)"
        case .subtle: de ? "Etwas \(way)" : "A bit \(way)"
        case .moderate: way.prefix(1).uppercased() + way.dropFirst()
        case .strong: de ? "Viel \(way)" : "Much \(way)"
        }
        return "\(amount) \(target(edit.target, de: de))"
    }

    static func limitation(_ l: EQTuner.Limitation?, de: Bool = false) -> (text: String, icon: String) {
        switch l {
        case .spatial:
            de ? ("Bühne / Räumlichkeit ist keine EQ-Sache — das ist Stereobreite und Hardware. Für Trennung versuch „matschig“ oder „nicht getrennt“.", "info.circle")
               : ("Soundstage / spaciousness isn't an EQ thing — that's stereo width and the hardware. For separation, try “muddy” or “not separated”.", "info.circle")
        case .volume:
            de ? ("Das ist die Gesamtlautstärke, keine Klangfarbe — das ändert ein EQ nicht.", "info.circle")
               : ("That's overall loudness, not tone — EQ won't change it.", "info.circle")
        case .ambiguous:
            de ? ("Das Wort ist zweideutig — meinst du mehr Körper/Wärme, oder die harten Mitten zähmen? Sag, was.", "info.circle")
               : ("That word is ambiguous — do you mean more body/warmth, or tame the hard mids? Say which.", "info.circle")
        case .distortion:
            de ? ("Verzerrung/Übersteuern ist die Aufnahme oder die Lautstärke — das kann ein EQ nicht sauber beheben. Dreh ggf. leiser.", "info.circle")
               : ("Distortion/clipping is the source or the volume — EQ can't clean that up. Try turning it down.", "info.circle")
        case .none:
            de ? ("Zu unklar, um es sicher zuzuordnen — versuch's kürzer und genauer.", "questionmark.circle")
               : ("Too unclear to map confidently — try shorter and more precise.", "questionmark.circle")
        }
    }
}
