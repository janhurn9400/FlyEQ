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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            header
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
        .interactiveDismissDisabled()
        .presentationBackground(scheme == .dark ? Color(red: 0.09, green: 0.09, blue: 0.12) : Color(red: 0.96, green: 0.96, blue: 0.98))
        .animation(.smooth, value: test.phase)
        .animation(.smooth, value: test.hold)
        #if os(macOS)
        .frame(width: 460, height: 600)
        #endif
    }

    private var header: some View {
        HStack {
            Text("Hearing Test").font(.app(.headline, weight: .bold))
            Spacer()
            if test.phase != .result {
                Button("Cancel") { test.cancel(); onClose() }.glassButton()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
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
            bullet("earbuds", String(localized: "Push the earbuds in so they seal well. A loose fit loses the low pitches."))
            bullet("hand.tap", String(localized: "Tap as soon as you hear a tone, even a very faint one. Each pitch comes back a few times, from quiet to louder: that makes the result exact. Sometimes nothing plays: then don't tap."))
            bullet("clock", String(localized: "About 5 minutes: right ear first, then left."))
            bullet("cross.case", String(localized: "Not a medical test. It compares how well you hear different pitches, not how well you hear overall."))
            TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    checks
                    Button("Start", systemImage: "play.fill") { test.start() }
                        .buttonStyle(.glassProminent)
                        .disabled(!canStart)
                }
            }
            .padding(.top, 6)
        }
        #if os(iOS)
        .onAppear { try? AVAudioSessionActivator.activate() }
        #endif
    }

    private var canStart: Bool {
        test.model.canUseHearing && SystemVolume.isBluetoothOutput && (SystemVolume.canSet || SystemVolume.isOnTarget)
    }

    @ViewBuilder private var checks: some View {
        if !test.model.canWrite {
            status(false, String(localized: "Connect the earbuds first."))
        } else if !test.model.canUseHearing {
            status(false, String(localized: "Only for earbuds whose factory tunings FlyEQ knows (AB157x)."))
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
        }
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(AppColor.accent)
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
                Button(action) { test.resume() }.buttonStyle(.glassProminent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 16, style: .continuous))
    }

    // MARK: Result

    private var result: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your hearing compensation").font(.app(.title2, weight: .bold))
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
                Text("50 % is the usual starting point (hearing aids compensate about half of a loss).")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            .disabled(!test.enabled)
            if let b = test.hearing?.balanceHint { balance(b) }
            if let missing = test.hearing?.notHeard, !missing.isEmpty {
                note("exclamationmark.triangle", String(localized: "Not heard even at the loudest tone: \(missing.map(Self.hz).joined(separator: ", ")). The boost there is at most 12 dB. If this surprises you, have your hearing checked."))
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
                        .buttonStyle(.glassProminent)
                }
            } else {
                HStack(spacing: 10) {
                    Button("Remove", role: .destructive) { test.remove(); onClose() }.glassButton()
                    Button("Retake Test") { test.retake() }.glassButton()
                    Spacer(minLength: 0)
                    Button("Done") { onClose() }.buttonStyle(.glassProminent)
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
            ? String(localized: "Your left ear needs about \(db) dB more. The compensation is the same for both ears, so move the balance a little to the left: \(where_).")
            : String(localized: "Your right ear needs about \(db) dB more. The compensation is the same for both ears, so move the balance a little to the right: \(where_)."))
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

/// The ten band gains as bars (0 to +12 dB).
private struct GainBars: View {
    let gains: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(GraphicEQ.labels.enumerated()), id: \.offset) { i, label in
                let g = i < gains.count ? gains[i] : 0
                VStack(spacing: 4) {
                    Text(g > 0 ? "+\(Int(g))" : "0")
                        .font(.app(.caption2, weight: .demiBold)).monospacedDigit()
                        .foregroundStyle(g > 0 ? .primary : .secondary)
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(AppColor.accent.gradient)
                                .frame(height: max(3, geo.size.height * g / HearingProfile.maxBoost))
                                .opacity(g > 0 ? 1 : 0.3)
                        }
                    }
                    Text(label).font(.app(.caption2)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.smooth, value: gains)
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
/// the tone blob). It reacts where it is touched, like a soft lens on a spring: it gives way and tilts towards the
/// finger, the light gathers under it and a ripple runs out from that point; on release it wobbles back. The tap
/// counts on touch-down, not on release, so the measured reaction is not delayed by the press.
struct HearLens<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false
    /// Touch point relative to the centre, -1…1 on each axis (follows the finger while held).
    @State private var touch = CGPoint.zero
    /// Where the latest touch started (for the ripple) and how many there were (triggers ripple and haptics).
    @State private var rippleOrigin = CGPoint.zero
    @State private var taps = 0

    private static var size: CGFloat { 200 }

    var body: some View {
        let r = Self.size / 2
        let depth = pressed ? 1.0 : 0.0
        ZStack {
            HearLight(pull: CGSize(width: touch.x * r * 0.45 * depth, height: touch.y * r * 0.45 * depth))
                .frame(width: Self.size * 0.8, height: Self.size * 0.8)
                .clipShape(Circle())
                .blur(radius: 8)  // soft edge: towards the rim the glass shows clear
            Circle()
                .fill(.clear)
                .glassEffect(.clear.tint(AppColor.accent.opacity(0.35)), in: .circle)  // not .interactive(): that glass
                // grows when pressed and spilled over the rim while the lens gives way
            // Light gathering under the finger.
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: r * 0.55))
                .frame(width: Self.size, height: Self.size)
                .offset(x: touch.x * r * 0.6, y: touch.y * r * 0.6)
                .opacity(depth)
                .blendMode(.plusLighter)
                .clipShape(Circle())
            ripple
            // Specular edge: bright where the light comes from, fading round the lens.
            Circle()
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05), .white.opacity(0.45)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            label
                .offset(x: touch.x * 6 * depth, y: touch.y * 6 * depth)
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        // Gives way at the finger: tilts away from it, shrinks a little and shifts towards it.
        .rotation3DEffect(.degrees(reduceMotion ? 0 : 7 * depth * hypot(touch.x, touch.y)),
                          axis: (x: -touch.y, y: touch.x + 0.001, z: 0), perspective: 0.3)  // never a zero axis (NaN)
        .scaleEffect(pressed ? 0.9 : 1)  // sinks in; with the tilt it stays inside its resting size
        .offset(x: touch.x * 5 * depth, y: touch.y * 5 * depth)
        .shadow(color: AppColor.accent.opacity(pressed ? 0.2 : 0.3), radius: pressed ? 8 : 14, y: pressed ? 3 : 6)
        .animation(pressed ? .spring(duration: 0.25, bounce: 0.2) : .spring(duration: 0.55, bounce: 0.4), value: pressed)
        .animation(.interactiveSpring(duration: 0.2), value: touch)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let p = Self.unit(value.location)
                if !pressed {
                    rippleOrigin = p
                    taps += 1
                    action()
                }
                pressed = true
                touch = p
            }
            .onEnded { _ in pressed = false })
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: taps)
        // Keyboard: space presses it in the middle.
        .background {
            Button("") { tapFromKeyboard() }
                .keyboardShortcut(.space, modifiers: [])
                .opacity(0)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("I hear it"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Tap as soon as you hear the tone"))
        .accessibilityAction { action() }
    }

    /// A ring running out from where the finger landed, fading as it reaches the rim.
    private var ripple: some View {
        Circle()
            .strokeBorder(.white.opacity(0.8), lineWidth: 2)
            .frame(width: Self.size, height: Self.size)
            .keyframeAnimator(initialValue: 0.0, trigger: taps) { content, t in
                content
                    .scaleEffect(0.1 + 1.3 * t)
                    .opacity(t == 0 ? 0 : (1 - t) * 0.9)
                    .offset(x: rippleOrigin.x * Self.size / 2 * (1 - t),
                            y: rippleOrigin.y * Self.size / 2 * (1 - t))
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    CubicKeyframe(1.0, duration: 0.7)
                    MoveKeyframe(0.0)
                }
            }
            .blur(radius: 1)
            .clipShape(Circle())
            .allowsHitTesting(false)
    }

    private func tapFromKeyboard() {
        rippleOrigin = .zero
        touch = .zero
        taps += 1
        action()
        pressed = true
        Task { try? await Task.sleep(for: .milliseconds(120)); pressed = false }
    }

    private static func unit(_ p: CGPoint) -> CGPoint {
        let r = size / 2
        var x = (p.x - r) / r, y = (p.y - r) / r
        let len = hypot(x, y)
        if len > 1 { x /= len; y /= len }
        return CGPoint(x: x, y: y)
    }
}

/// Blue light under the glass: three soft blobs in shades of the accent colour, drifting slowly (still with
/// Reduce Motion).
private struct HearLight: View {
    /// Pulls the blobs towards a point (the finger), in points.
    var pull: CGSize = .zero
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
                        .offset(x: cos(t * b.speed + b.phase) * 36 + pull.width * (1 - 0.2 * Double(i)),
                                y: sin(t * b.speed * 1.3 + b.phase) * 36 + pull.height * (1 - 0.2 * Double(i)))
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
