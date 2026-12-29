import RaceKit
import SwiftUI

/// Intro, the A/B comparisons (two glass tiles, the playing one lit), then the result as a tone drop that can be
/// fine-tuned, with a factory-tuning comparison. Saving makes it a new EQ.
struct SoundFinderView: View {
    @State var finder: SoundFinder
    var onClose: () -> Void
    @Namespace private var glass
    @State private var confirmClose = false
    /// The list is full: pick an EQ to delete, then the result is saved.
    @State private var makeRoom = false

    var body: some View {
        page
        .makeRoom($makeRoom) { finder.save(); onClose() }
        // Swipe to close: at the start nothing is lost. Later, ask first: stop the comparisons, or save the result.
        .sheetDismissal(allowed: finder.phase == .intro) {
            confirmClose = true
        } onDismiss: {
            finder.cancel()
        }
        // Mac: another profile was chosen in the menu (only possible at the start); its factory tuning is another one.
        .onChange(of: finder.model.currentProfileID) { onClose() }
        .presentationBackground { SheetPageBackground() }
        .animation(.spring(duration: 0.5, bounce: 0.25), value: finder.phase)
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
    }

    /// iPhone: a real navigation bar (title, the system close button). Mac: the window's own header.
    @ViewBuilder private var page: some View {
        #if os(iOS)
        NavigationStack {
            scroll
                // On the result there is no close button: the question about saving comes up over the page.
                .modifier(SaveQuestion(finder: finder, isPresented: confirming(.result), save: save, onClose: onClose))
                .navigationTitle("Find My Sound")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if finder.phase != .result {
                        ToolbarItem(placement: .cancellationAction) { cancelButton }
                    }
                }
                .containerBackground(.clear, for: .navigation)
        }
        #else
        VStack(spacing: 0) {
            header
            scroll
        }
        #endif
    }

    private var scroll: some View {
            ScrollView {
                Group {
                    switch finder.phase {
                    case .intro: intro
                    case .running: running
                    case .result: result
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
    }

    /// Saves the result and closes; with the list full, asks which EQ makes room first.
    private func save() {
        if model.canAddEQ {
            finder.save()
            onClose()
        } else {
            makeRoom = true
        }
    }

    /// The swipe's question, shown only by the view that belongs to `phase`.
    private func confirming(_ phase: SoundFinder.Phase) -> Binding<Bool> {
        finder.phase == phase ? $confirmClose : .constant(false)
    }

    private var header: some View {
        HStack {
            Text("Find My Sound").font(.app(.headline, weight: .bold))
                // On the result there is no Cancel button: the question about saving grows out of the title.
                .modifier(SaveQuestion(finder: finder, isPresented: confirming(.result), save: save, onClose: onClose))
            Spacer()
            if finder.phase != .result { cancelButton }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(AppColor.accent)
                .symbolEffect(.bounce, options: .nonRepeating)
            Text("Which sound do you like?")
                .font(.app(.title2, weight: .bold))
            Text("Play music you know well. FlyEQ plays it in two versions, A and B, and you pick the one you like better. After about ten comparisons you have your own EQ.")
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            bullet("slider.horizontal.3", String(localized: "It tries more or less bass, mids and treble, on top of \(model.presetName(finder.base)), the factory tuning that plays now."))
            bullet("speaker.wave.2", String(localized: "Both versions play equally loud, and which side gets the change is random: louder or \u{201C}A\u{201D} should not win by itself."))
            bullet("arrow.left.arrow.right", String(localized: "Switch between A and B as often as you like. No difference? Say so, that is an answer too."))
            bullet("checkmark.seal", String(localized: "Two pairs come back to check your answers. Then a blind final round: your sound against the factory tuning."))
            if model.hearing?.enabled == true {
                bullet("ear.badge.waveform", String(localized: "Your personal tuning stays on, so you judge the sound as it will play."))
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    checks
                    Button("Start", systemImage: "play.fill") { finder.start() }
                        .startButton()
                        .disabled(!finder.canStart)
                }
                .animation(.smooth, value: [PlaybackWatcher.isPlaying, finder.canStart, model.canWrite, model.isBusyWithEarbuds])
            }
            .padding(.top, 6)
        }
    }

    private var model: AppModel { finder.model }

    /// While comparing, the close button asks first, like a swipe does; before that it just closes.
    private func closeTapped() {
        if finder.phase == .running { confirmClose = true } else { finder.cancel(); onClose() }
    }

    private var cancelButton: some View {
        #if os(iOS)
        CloseButton { closeTapped() }
            // A swipe asks here, so the question grows out of the button that does the same.
            .confirmationDialog("Stop Find My Sound?", isPresented: confirming(.running), titleVisibility: .visible) {
                Button("Stop", role: .destructive) { finder.cancel(); onClose() }
                Button("Continue", role: .cancel) {}
            } message: {
                Text("Your answers so far are lost.")
            }
        #else
        Button("Cancel") { closeTapped() }.glassButton()
            .confirmationDialog("Stop Find My Sound?", isPresented: confirming(.running), titleVisibility: .visible) {
                Button("Stop", role: .destructive) { finder.cancel(); onClose() }
                Button("Continue", role: .cancel) {}
            } message: {
                Text("Your answers so far are lost.")
            }
        #endif
    }

    @ViewBuilder private var checks: some View {
        if !model.canWrite {
            status(false, String(localized: "Connect the earbuds first."))
        } else if model.isBusyWithEarbuds {
            status(false, String(localized: "The earbuds are playing another test or preview. Close it first."))
        } else if !finder.canStart {
            status(false, String(localized: "Only for earbuds whose factory tunings FlyEQ knows (AB157x)."))
        }
        let playing = PlaybackWatcher.isPlaying
        status(playing, playing ? String(localized: "Music is playing")
                                : String(localized: "Start your music: the earbuds take an EQ only while something plays"))
        if !playing {
            MusicAppButton { app in
                Label(app.map { String(localized: "Open \($0.name)") } ?? String(localized: "Open Music App"),
                      systemImage: "music.note")
            }
            .glassButton()
            .transition(.opacity)
        }
    }

    private func status(_ ok: Bool, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout))
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? AppColor.good : AppColor.warn)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
        }
        .animation(.smooth, value: ok)
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            // One width for every symbol, so all texts start in one line.
            Image(systemName: symbol).foregroundStyle(AppColor.accent).frame(width: 28)
        }
    }

    // MARK: Comparisons

    static func listenFor(_ axis: Int) -> String {
        switch axis {
        case 0: String(localized: "Listen to the bass: a part with drums or a bassline works best.")
        case 1: String(localized: "Listen to the vocals: close and clear, or more relaxed? A part with singing works best.")
        default: String(localized: "Listen to the treble: a part with cymbals or hi-hats works best.")
        }
    }

    static func listenSymbol(_ axis: Int) -> String {
        switch axis {
        case 0: "speaker.wave.1"
        case 1: "music.mic"
        default: "sparkles"
        }
    }

    private var running: some View {
        VStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(finder.isFinal ? String(localized: "Final check")
                         : finder.isCheck ? String(localized: "Once more, to be sure") : String(localized: "Which sounds better?"))
                        .font(.app(.title3, weight: .bold))
                        .contentTransition(.opacity)
                    Spacer()
                    Text("\(finder.comparison) of up to \(finder.maxComparisons)")
                        .font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                ProgressView(value: finder.progress).tint(AppColor.accent)
            }
            .animation(.smooth, value: finder.comparison)

            if finder.isFinal {
                // Blind: which side is which stays hidden until the result.
                Label("One is the sound you found, the other the factory tuning. Which do you like better?", systemImage: "eye.slash")
                    .font(.app(.callout, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            } else if let axis = finder.axis {
                // What to listen for, and the kind of passage that has it (blind: not which side has more).
                Label(Self.listenFor(axis), systemImage: Self.listenSymbol(axis))
                    .font(.app(.callout, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                    .animation(.smooth, value: axis)
                    .geometryGroup()
            }

            GlassGroup(spacing: 18) {
                HStack(spacing: 14) {
                    tile(.a)
                    tile(.b)
                }
            }
            .id(finder.comparison)  // each pair comes in fresh
            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity),
                                    removal: .opacity))

            Text(finder.canAnswer ? String(localized: "Switch as often as you like, then choose.")
                                  : String(localized: "Listen to both: tap A and B."))
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button { finder.choose(.a) } label: {
                        Text("A is better").frame(maxWidth: .infinity)
                    }
                    Button { finder.choose(.b) } label: {
                        Text("B is better").frame(maxWidth: .infinity)
                    }
                }
                .prominentButton()
                .controlSize(.large)
                .disabled(!finder.canAnswer)
                HStack(spacing: 10) {
                    Button { finder.choose(nil) } label: {
                        Text("No difference").frame(maxWidth: .infinity)
                    }
                    .disabled(!finder.canAnswer)
                    .opacity(finder.canAnswer ? 1 : 0.45)  // the glass style keeps full text colour when disabled
                    if finder.canSkip {
                        // A quiet passage or one without this control: set the pair aside, it comes again later.
                        Button { finder.skip() } label: {
                            Text("Ask Again Later").frame(maxWidth: .infinity)
                        }
                        .help(String(localized: "Hard to hear with this part of the song. The comparison comes again later; meanwhile skip to a part that suits it."))
                        .transition(.opacity)
                    }
                }
                .glassButton()
                .controlSize(.large)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .animation(.smooth, value: finder.canAnswer)
            .animation(.smooth, value: finder.canSkip)
            .geometryGroup()   // moves with the page, which springs to the next pair
            .sensoryFeedback(.success, trigger: finder.comparison)

            HStack {
                if finder.comparison > 1 {
                    Button("Back", systemImage: "arrow.uturn.backward") { finder.back() }
                        .glassButton()
                        .transition(.opacity)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if !PlaybackWatcher.isPlaying {
                        // Tapping it leads to the music app (or a menu of them), the quickest way back to playing.
                        MusicAppButton(labelWithoutApps: true) { _ in
                            Label("Is your music playing?", systemImage: "music.note")
                                .font(.app(.caption))
                                .foregroundStyle(AppColor.warn)
                        }
                        .buttonStyle(.plain)
                        .menuStyle(.button)
                    }
                }
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.3), value: finder.comparison)
    }

    /// One side: a big glass tile, lit while it plays.
    private func tile(_ side: SoundFinder.Side) -> some View {
        let isPlaying = finder.playing == side
        let wasHeard = finder.heard.contains(side)
        return Button {
            withAnimation(.spring(duration: 0.4, bounce: 0.35)) { finder.play(side) }
        } label: {
            VStack(spacing: 10) {
                Text(side == .a ? "A" : "B")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(isPlaying ? .white : .primary)
                Group {
                    if isPlaying {
                        Label("Playing", systemImage: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: true)
                    } else if wasHeard {
                        Label("Heard", systemImage: "checkmark")
                    } else {
                        Label("Listen", systemImage: "play.fill")
                    }
                }
                .font(.app(.callout, weight: .demiBold))
                .foregroundStyle(isPlaying ? .white.opacity(0.9) : .secondary)
                .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, minHeight: 170)
            .contentShape(.rect(cornerRadius: 30))
        }
        .buttonStyle(.plain)
        .appGlass(isPlaying ? .regular.tint(AppColor.accent).interactive() : .regular.interactive(),
                     in: .rect(cornerRadius: 30, style: .continuous))
        .appGlassID(side == .a ? "a" : "b", in: glass)
        .scaleEffect(isPlaying ? 1 : 0.95)
        .sensoryFeedback(.selection, trigger: isPlaying)
        .accessibilityLabel(side == .a ? Text("Version A") : Text("Version B"))
        .accessibilityValue(isPlaying ? Text("Playing") : Text(""))
        #if os(macOS)
        .keyboardShortcut(side == .a ? KeyEquivalent.leftArrow : KeyEquivalent.rightArrow, modifiers: [])
        #endif
    }

    // MARK: Result

    private var result: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(finder.isFlat ? String(localized: "No clear preference") : String(localized: "Your sound"))
                .font(.app(.title2, weight: .bold))
            Text(finder.isFlat
                 ? String(localized: "You heard no difference that mattered to you, so \(model.presetName(finder.base)) already suits you. You can still shape it below.")
                 : String(localized: "Built on \(model.presetName(finder.base)). Fine-tune it by dragging, and compare it with the factory tuning; both play equally loud."))
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)

            ToneBlob(tone: finder.tone, names: SoundAxes.names) { finder.adjust($0) }
                .frame(maxWidth: 380)
                .frame(maxWidth: .infinity)

            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 2) {
                        Text(SoundAxes.names[i]).font(.app(.caption, weight: .demiBold)).foregroundStyle(.secondary)
                        Text(Self.db(finder.tone[i]))
                            .font(.app(.title3, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: finder.tone[i]))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 10)
            .appGlass(.regular, in: .rect(cornerRadius: 18, style: .continuous))
            .animation(.smooth, value: finder.tone)

            if !finder.isFlat { FoundChoices(found: finder.search.tone) }

            Picker("Compare", selection: Binding(get: { finder.comparing }, set: { finder.compare(factory: $0) })) {
                Text("Your sound").tag(false)
                Text("Factory tuning").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let verdict = finder.verdict {
                switch verdict {
                case .confirmed:
                    note("checkmark.seal", String(localized: "Blind final check: you picked your sound over the factory tuning. It really is better for you."))
                case .factoryPreferred:
                    note("exclamationmark.triangle", String(localized: "Blind final check: you picked the factory tuning over your sound. The changes may not help you; compare both below before saving."))
                case .unclear:
                    note("equal.circle", String(localized: "Blind final check: your sound and the factory tuning were hard to tell apart. The difference is small."))
                }
            }
            if finder.hadInconsistency {
                note("exclamationmark.triangle", String(localized: "A pair that came back got a different answer the second time, so that part was softened. The difference there was probably small."))
            } else if !finder.search.checks.isEmpty {
                note("checkmark.seal", String(localized: "Your answers held up when pairs came back: the result is clear."))
            }
            note("info.circle", String(localized: "Saved as a new EQ in the app. Like any EQ you can edit it, share it or put it on the earbuds."))

            HStack(spacing: 10) {
                Button("Discard") { finder.cancel(); onClose() }.glassButton()
                Button("Back", systemImage: "arrow.uturn.backward") { finder.back() }.glassButton()
                Spacer(minLength: 0)
                Button("Save as EQ", systemImage: "checkmark") { save() }
                    .prominentButton()
            }
        }
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.caption)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    private static func db(_ v: Double) -> String {
        v == 0 ? "0 dB" : String(format: "%+d dB", Int(v))
    }
}

#if os(iOS)
extension View {
    /// "Find my sound" (iOS), presented from the app's root view like the hearing test.
    func soundFinderSheet(_ model: AppModel) -> some View {
        sheet(isPresented: Binding(get: { model.soundFinderOpen }, set: { model.soundFinderOpen = $0 })) {
            SoundFinderView(finder: SoundFinder.make(model)) { model.soundFinderOpen = false }
                .zoomed(from: model.sheetSource)
        }
        #if DEBUG
        // Screenshot hook: `-showSoundFinder` opens it after launch.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-showSoundFinder") else { return }
            try? await Task.sleep(for: .seconds(2))
            model.soundFinderOpen = true
        }
        #endif
    }
}
#endif

/// The question when the result is closed without saving.
private struct SaveQuestion: ViewModifier {
    let finder: SoundFinder
    let isPresented: Binding<Bool>
    let save: () -> Void
    let onClose: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Save your sound?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Save as EQ") { save() }
            Button("Discard", role: .destructive) { finder.cancel(); onClose() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Otherwise your new sound is lost.")
        }
    }
}

extension View {
    /// The button that starts a test: wide and large, the page's main action.
    func startButton() -> some View {
        prominentButton()
            .controlSize(.large)
            .flexibleButtonSizing()
            .frame(maxWidth: .infinity)
    }
}

/// What the blind comparisons found per control, in words: the sides were hidden while choosing, so this is where the
/// direction is revealed. Shown on the result and on a saved find's page; from the search, not from dragging.
struct FoundChoices: View {
    let found: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("In the comparisons you chose").font(.app(.subheadline, weight: .demiBold))
            ForEach(0..<3, id: \.self) { i in
                let v = found.indices.contains(i) ? found[i] : 0
                Label {
                    HStack {
                        Text(Self.choice(axis: i, v)).font(.app(.callout))
                        Spacer(minLength: 8)
                        if v != 0 {
                            Text(v > 0 ? String(format: "%+d dB", Int(v)) : String(format: "%d dB", Int(v)))
                                .font(.app(.callout)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: v > 0 ? "arrow.up" : v < 0 ? "arrow.down" : "equal").foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func choice(axis: Int, _ v: Double) -> String {
        switch (axis, v < 0 ? -1 : v == 0 ? 0 : 1) {
        case (0, 1): String(localized: "More bass")
        case (0, -1): String(localized: "Less bass")
        case (0, _): String(localized: "Bass as it was")
        case (1, 1): String(localized: "Clearer vocals")
        case (1, -1): String(localized: "More relaxed vocals")
        case (1, _): String(localized: "Vocals as they were")
        case (_, 1): String(localized: "Brighter treble")
        case (_, -1): String(localized: "Softer treble")
        default: String(localized: "Treble as it was")
        }
    }
}
