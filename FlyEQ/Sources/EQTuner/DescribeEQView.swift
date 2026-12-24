import Combine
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
    @FocusState private var focused: Bool

    private var eq: CustomEQ? { model.customEQ(id) }
    private var theme: PresetTheme { PresetTheme.at(eq?.effectiveTheme ?? 0) }
    private var showingResult: Bool { (result?.intent.edits.isEmpty == false) }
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
        VStack(spacing: 0) {
            header
            GeometryReader { geo in
                ScrollView {
                    Group {
                        if showingResult {
                            resultCard
                        } else {
                            composeContent.transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        #if os(iOS)
        .presentationBackground { auraBackground }
        .presentationDragIndicator(.visible)
        #endif
        .animation(.smooth(duration: 0.45), value: showingResult)
        .animation(.smooth, value: running)
        .sensoryFeedback(.impact(weight: .medium), trigger: tappedCreate)
        .sensoryFeedback(.success, trigger: applied)
        #if os(macOS)
        .frame(width: 520, height: 660)
        #endif
        .background { auraBackground }
        .onAppear {
            if let eq {
                startedFlat = eq.bands.allSatisfy { $0.gain == 0 }
                base = eq.base
            }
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
            Button("Done") { dismiss() }.glassButton()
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
                Button(action: run) {
                    Label(buttonTitle, systemImage: "wand.and.stars")
                        .font(.app(.title3, weight: .demiBold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .glassButton()
                .controlSize(.large)
                .disabled(!hasWish || running)
                .opacity(hasWish ? 1 : 0)
                .allowsHitTesting(hasWish)
                if let result { limitationLine(result) }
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
                Text(annotatedWish(interpreted, result.intent.edits))
                    .font(wishFont)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textRenderer(KaraokeReveal(progress: reduceMotion ? 1 : sweep))

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(result.intent.edits.enumerated()), id: \.offset) { i, edit in
                        lyricRow(edit, index: i)
                    }
                }

                actions(result)
                    .modifier(LyricLine(shown: resultShown, index: result.intent.edits.count, reduce: reduceMotion))
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { Color.clear.appGlass(.regular, in: RoundedRectangle(cornerRadius: 26)) }
            .transition(.scale(scale: 0.97).combined(with: .opacity))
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
                Label("Interpreted by on-device AI — please check it matches.", systemImage: "sparkles")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { startOver() } label: { Label("Edit wish", systemImage: "pencil").oneLine() }
                    .glassButton()
                Button { apply(r) } label: {
                    Label(startedFlat ? "Create this EQ" : "Apply change", systemImage: "checkmark").oneLine()
                }
                .prominentButton()
            }
        }
    }

    /// Nothing to apply (a limitation or an unclear wish): one honest line so they can rephrase.
    private func limitationLine(_ r: TunerResult) -> some View {
        let m = EQTunerCopy.limitation(r.intent.limitation)
        return Label(m.text, systemImage: m.icon)
            .font(.app(.subheadline)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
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
                Text("\(reduce ? "Less" : "More") \(edit.target.label)")
                    .font(.app(.title3, weight: .demiBold))
                Text("\(EQTunerCopy.intensity(edit.intensity))\(edit.gentle ? " · gentle" : "") · around \(freqLabel(edit.target.centerHz))")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(LyricLine(shown: resultShown, index: index, reduce: reduceMotion))
    }

    private func freqLabel(_ hz: Double) -> String {
        hz >= 1000 ? String(format: "%.1f kHz", hz / 1000) : "\(Int(hz.rounded())) Hz"
    }

    /// The wish as an attributed string: recognised spans get the direction colour, the rest stays plain.
    private func annotatedWish(_ input: String, _ edits: [EQTuner.Edit]) -> AttributedString {
        var s = AttributedString(input)
        s.foregroundColor = .primary
        let n = input.count
        for edit in edits {
            guard let span = edit.span else { continue }
            let start = max(0, span.start)
            let end = min(n, span.start + span.length)
            guard start < end else { continue }
            let lo = s.index(s.startIndex, offsetByCharacters: start)
            let hi = s.index(s.startIndex, offsetByCharacters: end)
            s[lo..<hi].foregroundColor = edit.direction == .reduce ? .orange : .accentColor
        }
        return s
    }

    // MARK: Run / apply

    private func run() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        focused = false
        running = true
        tappedCreate += 1               // a soft tap as it starts listening
        result = nil
        resultShown = false
        sweep = 0
        interpreted = input
        withAnimation(.easeOut(duration: 0.5)) { auraPulse = 1.8 }   // the aura blooms
        Task {
            let r = await EQTunerService.interpret(input)
            await MainActor.run {
                result = r
                running = false
                guard !r.intent.edits.isEmpty else {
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
        withAnimation(.smooth) {
            result = nil
            resultShown = false
            sweep = 0
            auraPulse = 1
        }
        focused = true
    }

    /// The user bands the suggestion produces: replaces a flat curve, adds to an existing one.
    private func candidateBands(_ r: TunerResult) -> [PEQBand] {
        let add = r.intent.suggestedBands
        if startedFlat { return add }
        return (eq?.bands ?? []) + add
    }

    private func apply(_ r: TunerResult) {
        guard var current = eq else { return }
        let bands = candidateBands(r)
        guard !bands.isEmpty else { return }
        current.bands = bands
        current.base = base
        current.mode = .parametric
        applied += 1                  // success tap
        model.updateCustom(current)   // stores and, while active, sends live via the approved 0x0E03 path
        dismiss()
    }
}

// MARK: - Immersive composer

/// The immersive input (iPhone and Mac): the wish written huge across the window (no boxed field), each letter easing
/// in as it's typed, like Apple Music lyrics. A transparent `TextField` behind it does the real capturing and editing,
/// and lends its native (correctly placed) caret; the visible glyphs are drawn by us so we can animate them.
private struct LyricComposer: View {
    @Binding var text: String
    @FocusState.Binding var focused: Bool
    var font: Font
    /// How many characters have "landed"; the newest eases in from this.
    @State private var revealed: Double = 0
    @State private var lastCount = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Real capture: keyboard, editing, selection, caret — but its own glyphs are invisible (we draw them).
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(font)
                .lineSpacing(6)
                .foregroundStyle(.clear)
                .tint(Color.accentColor)
                .focused($focused)
                .frame(maxWidth: .infinity, alignment: .topLeading)

            if text.isEmpty {
                Text("Just start typing…")
                    .font(font).foregroundStyle(.tertiary)
                    .allowsHitTesting(false)
            } else {
                Text(text)
                    .font(font)
                    .lineSpacing(6)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .textRenderer(LiveType(revealed: revealed))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onTapGesture { focused = true }
        .onChange(of: text) { _, new in
            if new.count > lastCount {
                withAnimation(.smooth(duration: 0.3)) { revealed = Double(new.count) }
            } else {
                revealed = Double(new.count)   // backspace / paste shrink: no entrance
            }
            lastCount = new.count
        }
        .onAppear { revealed = Double(text.count); lastCount = text.count }
    }
}

/// Per-letter live reveal: the newest glyph eases in (fade + rise + de-blur); earlier glyphs are fully drawn.
private struct LiveType: TextRenderer, Animatable {
    var revealed: Double
    var animatableData: Double {
        get { revealed }
        set { revealed = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let glyphs = layout.flatMap { line in line.flatMap { run in run } }
        for (i, glyph) in glyphs.enumerated() {
            let r = min(max(revealed - Double(i), 0), 1)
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

// MARK: - Cycling examples (no pill, soft cross-fade)

/// Example wishes that rotate one at a time with a gentle fade/rise — a hint, not a boxed list. Tap to use one.
private struct ExampleCarousel: View {
    let examples: [String]
    let onPick: (String) -> Void
    @State private var i = 0
    private let timer = Timer.publish(every: 3.4, on: .main, in: .common).autoconnect()

    var body: some View {
        Button { onPick(examples[i]) } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.body).foregroundStyle(.tertiary)
                Text(examples.isEmpty ? "" : examples[i])
                    .font(.app(.title3))
                    .foregroundStyle(.secondary)
                    .id(i)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onReceive(timer) { _ in
            guard examples.count > 1 else { return }
            withAnimation(.smooth(duration: 0.5)) { i = (i + 1) % examples.count }
        }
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
    static func intensity(_ i: EQTuner.Intensity) -> String {
        switch i {
        case .subtle: "subtle"
        case .moderate: "moderate"
        case .strong: "strong"
        }
    }

    static func limitation(_ l: EQTuner.Limitation?) -> (text: String, icon: String) {
        switch l {
        case .spatial:
            ("Soundstage / spaciousness isn't an EQ thing — that's stereo width and the hardware. For separation, try “muddy” or “not separated”.", "info.circle")
        case .volume:
            ("That's overall loudness, not tone — EQ won't change it.", "info.circle")
        case .ambiguous:
            ("That word is ambiguous — do you mean more body/warmth, or tame the hard mids? Say which.", "info.circle")
        case .none:
            ("Too unclear to map confidently — try shorter and more precise.", "questionmark.circle")
        }
    }
}
