import RaceKit
import SwiftUI
#if os(iOS)
import AVFoundation
#endif

/// Intro, the test itself (one big "I hear it" button), then the result with a strength slider heard live. The
/// result is the hearing compensation that plays on top of every EQ.
struct HearingTestView: View {
    @State var test: HearingTest
    var onClose: () -> Void
    @State private var confirmCancel = false
    /// The test was running when the swipe asked to close it; it resumes if the user keeps going.
    @State private var pausedForConfirmation = false

    var body: some View {
        page
        // Swipe to close: at the start nothing is lost, the result counts as kept. During the test, ask first.
        .sheetDismissal(allowed: test.phase != .running) {
            pausedForConfirmation = test.hold == .none
            test.pause()
            confirmCancel = true
        } onDismiss: {
            if test.phase == .intro { test.cancel() }
        }
        // Mac: another profile was chosen in the menu. A result shown here is already kept in its own profile.
        .onChange(of: test.model.currentProfileID) { onClose() }
        .presentationBackground { SheetPageBackground() }
        .animation(.smooth, value: test.phase)
        .animation(.smooth, value: test.hold)
        #if os(macOS)
        .frame(width: 460, height: 600)
        #endif
    }

    /// iPhone: a real navigation bar (title, the system close button). Mac: the window's own header.
    @ViewBuilder private var page: some View {
        #if os(iOS)
        NavigationStack {
            scroll
                .navigationTitle("Hearing Test")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if test.phase != .result {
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
                    switch test.phase {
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

    private var header: some View {
        HStack {
            Text("Hearing Test").font(.app(.headline, weight: .bold))
            Spacer()
            if test.phase != .result { cancelButton }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    /// During the test the close button asks first, like a swipe does (and pauses the tones meanwhile).
    private func closeTapped() {
        if test.phase == .running {
            pausedForConfirmation = test.hold == .none
            test.pause()
            confirmCancel = true
        } else {
            test.cancel()
            onClose()
        }
    }

    private var cancelButton: some View {
        Group {
            #if os(iOS)
            CloseButton { closeTapped() }
            #else
            Button("Cancel") { closeTapped() }.glassButton()
            #endif
        }
        // A swipe asks here, so the question grows out of the button that does the same.
        .confirmationDialog("Cancel the hearing test?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancel Test", role: .destructive) { test.cancel(); onClose() }
            Button("Continue Test", role: .cancel) {
                if pausedForConfirmation { test.resume() }
            }
        } message: {
            Text("Your answers so far are lost.")
        }
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "ear.badge.waveform")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(AppColor.accent)
            Text("An EQ for your ears")
                .font(.app(.title2, weight: .bold))
            Text("FlyEQ plays quiet tones at eight pitches on each ear. It then boosts the pitches you hear less well, on top of every EQ you choose: your presets and your own EQs keep their sound.")
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            bullet("speaker.slash", String(localized: "Find a quiet place. Noise cancellation is on during the test, your EQ is paused."))
            bullet("slider.horizontal.3", String(localized: "If your earbuds offer filters for noise cancellation, choose the one with the least hiss before you start. Keep it for listening to music, too: the hiss is part of what the test measures."))
            if test.model.isHeadphones {
                bullet("headphones", String(localized: "Put the ear cushions all the way around your ears so they seal well. A loose fit loses the low pitches."))
            } else {
                bullet("earbuds", String(localized: "Push the earbuds in so they seal well. A loose fit loses the low pitches."))
            }
            bullet("hand.tap", String(localized: "Tap as soon as you hear a tone, even a very faint one. Each pitch comes back a few times, from quiet to louder: that makes the result exact. Sometimes nothing plays: then don't tap."))
            bullet("clock", String(localized: "About 5 minutes: right ear first, then left."))
            bullet("cross.case", String(localized: "Not a medical test. It compares how well you hear different pitches, not how well you hear overall."))
            TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    checks
                    Button("Start", systemImage: "play.fill") { test.start() }
                        .startButton()
                        .disabled(!canStart)
                }
                .animation(.smooth, value: [canStart, test.model.canWrite, test.model.canUseHearing, test.model.isBusyWithEarbuds])
            }
            .padding(.top, 6)
        }
        #if os(iOS)
        .onAppear { try? AVAudioSessionActivator.activate() }
        #endif
    }

    private var canStart: Bool {
        test.model.canUseHearing && !test.model.isBusyWithEarbuds && SystemVolume.isBluetoothOutput && (SystemVolume.canSet || SystemVolume.isOnTarget)
    }

    @ViewBuilder private var checks: some View {
        if !test.model.canWrite {
            status(false, String(localized: "Connect the earbuds first."))
        } else if !test.model.canUseHearing {
            status(false, String(localized: "Only for earbuds whose factory tunings FlyEQ knows (AB157x)."))
        } else if test.model.isBusyWithEarbuds {
            status(false, String(localized: "The earbuds are playing another test or preview. Close it first."))
        }
        status(SystemVolume.isBluetoothOutput, SystemVolume.isBluetoothOutput
               ? String(localized: "Sound goes to the earbuds")
               : String(localized: "Choose the earbuds as the audio output"))
        if SystemVolume.canSet {
            status(true, String(localized: "FlyEQ sets the volume to 50 % and restores it afterwards"))
        } else {
            let v = Int(((SystemVolume.current ?? 0) * 100).rounded())
            status(SystemVolume.isOnTarget, SystemVolume.isOnTarget
                   ? String(localized: "Volume at 50 %")
                   : String(localized: "Set the volume to 50 % with the buttons (now \(v) %)"))
        }
    }

    private func status(_ ok: Bool, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout))
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? AppColor.good : AppColor.warn)
                .contentTransition(.symbolEffect(.replace))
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

    // MARK: Running

    private var running: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(test.ear.title).font(.app(.title3, weight: .bold))
                    Spacer()
                    Text("\(test.done) of \(HearingTest.total)")
                        .font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(value: test.progress).tint(AppColor.accent)
            }
            if let step = test.preparing {
                preparingCard(step)
            } else if test.hold == .none {
                hearButton
                Text(test.falseTap ? String(localized: "No tone was playing. Tap only when you hear one.")
                                   : String(localized: "Tap when you hear a tone, however quiet."))
                    .font(.app(.callout))
                    .foregroundStyle(test.falseTap ? AppColor.warn : .secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button("Pause", systemImage: "pause.fill") { test.pause() }.glassButton()
            } else {
                holdCard
            }
        }
        .animation(.smooth, value: test.preparing)
        .animation(.smooth, value: test.falseTap)
    }

    private var hearButton: some View {
        HearLens(action: test.heard) {
            VStack(spacing: 8) {
                Image(systemName: "ear").font(.system(size: 44, weight: .semibold))
                Text("I hear it").font(.app(.title3, weight: .bold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: test.done)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    /// The first seconds: what is being set up, so it does not look stuck.
    private func preparingCard(_ step: HearingTest.Prep) -> some View {
        let text = switch step {
        case .audio: String(localized: "Starting the sound …")
        case .tuning: String(localized: "Setting the factory tuning …")
        case .noise: String(localized: "Turning on noise cancellation …")
        case .volume: String(localized: "Setting the volume …")
        }
        return VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Getting ready").font(.app(.headline, weight: .bold))
            Text(text).font(.app(.callout)).foregroundStyle(.secondary).contentTransition(.opacity)
            Text("This takes a few seconds. The first tone follows by itself.")
                .font(.app(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .animation(.smooth, value: step)
    }

    private var holdCard: some View {
        let (symbol, title, detail, action): (String, String, String, String) = switch test.hold {
        case .ear: ("ear", String(localized: "Now the left ear"),
                    String(localized: "Same as before, the tones now play on the left."), String(localized: "Continue"))
        case .volume: ("speaker.wave.2", String(localized: "The volume changed"),
                       SystemVolume.canSet ? String(localized: "It must stay at 50 % so the tones are comparable.")
                                           : String(localized: "Set it back to 50 % with the buttons; the test continues by itself."),
                       String(localized: "Set to 50 % and continue"))
        case .noise: ("person.and.background.striped.horizontal", String(localized: "Noise cancellation is off"),
                      String(localized: "Quiet tones drown in the surroundings without it. Turn it on here or on the earbuds; the test continues by itself."),
                      String(localized: "Turn On Noise Cancellation"))
        case .output: ("headphones", String(localized: "The sound is not going to the earbuds"),
                       String(localized: "Choose the earbuds as the audio output again."), String(localized: "Continue"))
        default: ("pause.circle", String(localized: "Paused"), String(localized: "Continue when it is quiet around you."),
                  String(localized: "Continue"))
        }
        return VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.app(.headline, weight: .bold))
            Text(detail).font(.app(.callout)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if test.hold != .volume || SystemVolume.canSet {
                Button(action) { test.resume() }.prominentButton()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 16, style: .continuous))
    }

    // MARK: Result

    private var result: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your personal tuning").font(.app(.title2, weight: .bold))
            Text(test.gains.allSatisfy { $0 == 0 }
                 ? String(localized: "You hear all pitches about equally well, so there is little to adjust. Raise the strength to hear a difference.")
                 : String(localized: "Boosts the pitches you heard less well through these earbuds, on top of the EQ that plays. That includes the earbuds' own sound, not only your hearing. Listen while you move the slider."))
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            GainBars(gains: test.gains)
                .frame(height: 150)
                .padding(12)
                .background(AppColor.card, in: .rect(cornerRadius: 16, style: .continuous))
                .opacity(test.enabled ? 1 : 0.4)
            Toggle(isOn: Binding(get: { test.enabled }, set: { test.enabled = $0 })) {
                Text("On (switch off to compare)").font(.app(.callout, weight: .demiBold))
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Strength").font(.app(.callout, weight: .demiBold))
                    Spacer()
                    Text("\(Int((test.strength * 100).rounded())) %").monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: Binding(get: { test.strength }, set: { test.strength = $0 }), in: 0...1, step: 0.1)
                    .dragFeedback(test.strength) { _, new in abs(new - HearingProfile.defaultStrength) < 0.01 }
                Text("20 % is the starting point: a fixed EQ also lifts loud sounds, so it compensates less than a hearing aid.")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            .disabled(!test.enabled)
            if let b = test.hearing?.balanceHint { balance(b) }
            if let missing = test.hearing?.notHeard, !missing.isEmpty {
                note("exclamationmark.triangle", String(localized: "Not heard even at the loudest tone: \(missing.map(Self.hz).joined(separator: ", ")). The boost there is at most 6 dB. If this surprises you, have your hearing checked."))
            }
            if let low = test.hearing?.lowLoss {
                note("waveform.path", String(localized: "The low pitches (250–500 Hz) came out about \(Int(low.rounded())) dB weaker. With earbuds that is usually the fit or noise under the seal, not your hearing, so the boost there stays at most 3 dB. A deeper fit or other ear tips can help."))
            }
            if test.hearing?.inconsistent == true {
                note("exclamationmark.triangle", String(localized: "Some answers did not fit together (the repeated 1 kHz tone, or taps while nothing played). The result may be inaccurate: retake the test in a quiet place."))
            }
            note("info.circle", String(localized: "Plays on top of every EQ. EQs on the earbuds take it along when you save or update them (earbuds icon); with factory presets it plays while FlyEQ is connected. Never in shared presets."))
            if test.isNew {
                HStack(spacing: 10) {
                    Button("Discard") { test.cancel(); onClose() }.glassButton()
                    Button("Keep", systemImage: "checkmark") { onClose() }
                        .prominentButton()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Button("Keep and Find My Sound", systemImage: "music.note.list") {
                        // The test shrinks back into its row in Settings; Find my sound grows out of the row below.
                        #if os(iOS)
                        let source = test.model.sheetSource == "hearing.settings" ? "sound.settings" : nil
                        #else
                        let source: String? = nil
                        #endif
                        onClose()
                        SoundFinder.open(test.model, from: source, after: .milliseconds(700))
                    }
                    .glassButton()
                    Text(test.model.customEQs.contains { $0.found != nil }
                         ? String(localized: "You found your sound before this test. Find it again with the new tuning on top, so the two don't add up.")
                         : String(localized: "Optional next step with your own music: compare two versions at a time and get an EQ to your taste, with your personal tuning on top."))
                        .font(.app(.caption)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 10) {
                    Button("Remove", role: .destructive) { test.remove(); onClose() }.glassButton()
                    Button("Retake Test") { test.retake() }.glassButton()
                    Spacer(minLength: 0)
                    Button("Done") { onClose() }.prominentButton()
                }
            }
        }
    }

    private func balance(_ b: Double) -> some View {
        let where_: String
        #if os(iOS)
        where_ = String(localized: "Settings › Accessibility › Audio & Visual › Balance")
        #else
        where_ = String(localized: "System Settings › Sound › Output › Balance")
        #endif
        let db = Int(abs(b).rounded())
        return note("dial.medium", b > 0
            ? String(localized: "Your left ear needs about \(db) dB more. Your tuning is the same for both ears, so move the balance a little to the left: \(where_).")
            : String(localized: "Your right ear needs about \(db) dB more. Your tuning is the same for both ears, so move the balance a little to the right: \(where_)."))
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.footnote)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .foregroundStyle(.secondary)
    }

    private static func hz(_ f: Double) -> String { f >= 1000 ? "\(f / 1000 == (f / 1000).rounded() ? String(Int(f / 1000)) : String(f / 1000)) kHz" : "\(Int(f)) Hz" }
}

/// The ten band gains as bars (0 to +`HearingProfile.maxBoost` dB).
private struct GainBars: View {
    let gains: [Double]
    /// The bars grow from 0 one after another when the result appears.
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(GraphicEQ.labels.enumerated()), id: \.offset) { i, label in
                let g = i < gains.count ? gains[i] : 0
                VStack(spacing: 4) {
                    Text(g > 0 ? "+\(Int(g))" : "0")
                        .font(.app(.caption2, weight: .demiBold)).monospacedDigit()
                        .contentTransition(.numericText(value: g))
                        .foregroundStyle(g > 0 ? .primary : .secondary)
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(AppColor.accent.gradient)
                                .frame(height: max(3, geo.size.height * (grown ? g : 0) / HearingProfile.maxBoost))
                                .opacity(g > 0 ? 1 : 0.3)
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3).delay(Double(i) * 0.05), value: grown)
                    Text(label).font(.app(.caption2)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.smooth, value: gains)
        .onAppear { grown = true }
    }
}

#if os(iOS)
/// The volume can only be read while the app's audio session is active.
enum AVAudioSessionActivator {
    static func activate() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
    }
}
#endif

/// The "I hear it" button: a round, blue-tinted Liquid Glass lens with blue light drifting beneath it (same idea as
/// the tone blob). The glass is interactive: it reacts to the finger itself (the system's shimmer and give). The tap
/// counts on touch-down, not on release, so the press does not delay the measured reaction.
struct HearLens<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    /// The current press was counted when the finger landed: its release must not count again.
    @State private var touchCounted = false
    #if os(macOS)
    @State private var mouseDown = false
    #endif
    @State private var taps = 0

    private func press() {
        taps += 1
        action()
    }

    private static var size: CGFloat { 200 }

    var body: some View {
        ZStack {
            HearLight()
                .frame(width: Self.size * 0.8, height: Self.size * 0.8)
                .clipShape(Circle())
                .blur(radius: 8)  // soft edge: towards the rim the glass shows clear
            // A real system glass button: the shimmer and give under the finger come from iOS itself.
            Button {
                // A touch already counted when it landed; otherwise this is the keyboard (space).
                if touchCounted { touchCounted = false } else { press() }
            } label: {
                label
                    .frame(width: Self.size, height: Self.size)
                    .contentShape(Circle())
            }
            .clearGlassButton(tint: AppColor.accent.opacity(0.35))
            .buttonBorderShape(.circle)
            .keyboardShortcut(.space, modifiers: [])
            #if os(iOS)
            .gesture(TouchDown { touchCounted = true; press() })
            #else
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !mouseDown { mouseDown = true; touchCounted = true; press() } }
                .onEnded { _ in
                    mouseDown = false
                    // Released outside the button, its action never comes: the next press of the space bar counts.
                    Task { touchCounted = false }
                })
            #endif
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: AppColor.accent.opacity(0.3), radius: 14, y: 6)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: taps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("I hear it"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Tap as soon as you hear the tone"))
        .accessibilityAction { action() }
    }
}

#if os(iOS)
/// Reports the moment a finger lands, and nothing else: it fails right away, so the touch goes on to the glass
/// button underneath untouched (its own shimmer and give).
private struct TouchDown: UIGestureRecognizerRepresentable {
    let onDown: () -> Void

    final class Recognizer: UIGestureRecognizer {
        var onDown: (() -> Void)?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onDown?()
            state = .failed
        }
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let r = Recognizer()
        r.cancelsTouchesInView = false
        r.delaysTouchesBegan = false
        r.delaysTouchesEnded = false
        return r
    }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
        recognizer.onDown = onDown
    }
}
#endif

/// Blue light under the glass: three soft blobs in shades of the accent colour, drifting slowly (still with
/// Reduce Motion).
private struct HearLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let blobs: [(color: Color, size: CGFloat, speed: Double, phase: Double)] = [
        (AppColor.accent, 150, 0.5, 0),
        (Color(red: 0.35, green: 0.30, blue: 1.0), 120, 0.4, 2.1),
        (Color(red: 0.20, green: 0.75, blue: 1.0), 110, 0.62, 4.2),
    ]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            ZStack {
                AppColor.accent.opacity(0.45)
                ForEach(Self.blobs.indices, id: \.self) { i in
                    let b = Self.blobs[i]
                    Circle()
                        .fill(b.color)
                        .frame(width: b.size, height: b.size)
                        .offset(x: cos(t * b.speed + b.phase) * 36, y: sin(t * b.speed * 1.3 + b.phase) * 36)
                }
            }
            .blur(radius: 18)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// Debug (`-showHearLens`): the "I hear it" lens alone, to try how it reacts to touch.
struct HearLensDemo: View {
    @State private var count = 0
    var body: some View {
        VStack(spacing: 24) {
            HearLens(action: { count += 1 }) {
                VStack(spacing: 8) {
                    Image(systemName: "ear").font(.system(size: 44, weight: .semibold))
                    Text("I hear it").font(.app(.title3, weight: .bold))
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            }
            Text("\(count)").monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
#endif
