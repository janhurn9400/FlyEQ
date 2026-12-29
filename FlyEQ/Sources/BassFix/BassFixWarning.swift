import RaceKit
import SwiftUI

/// The way in: Settings › Experimental Settings › "Experimental Bass Fix (Max V3 TB)". The warning comes before the page,
/// whatever the headphones hold (nothing has been read then), once per pair of earbuds.
struct BassFixEntry: View {
    @Environment(AppModel.self) private var model
    @State private var warns = false
    @State private var accepted = false
    @State private var opens = false

    /// Always for a Max V3 TB, connected or not: the page itself says when it needs the headphones.
    static func isShown(_ model: AppModel) -> Bool { model.hasBassLimiter }

    var body: some View {
        Button {
            if model.bassFix.isUnlocked(model) { opens = true } else { warns = true }
        } label: {
            #if os(iOS)
            HStack {
                SettingsIconLabel(title: "Experimental Bass Fix (Max V3 TB)", symbol: "exclamationmark.triangle.fill")
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
            #else
            Text("Experimental Bass Fix (Max V3 TB) …")
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .navigationDestination(isPresented: $opens) { BassFixView().auraPage() }
        #else
        .sheet(isPresented: $opens) { MacSheet(height: 760, blocked: model.bassFix.isWriting) { BassFixView() } }
        #endif
        .sheet(isPresented: $warns, onDismiss: {
            // The page opens once the warning is gone: two presentations at a time get lost.
            if accepted { opens = true }
            accepted = false
        }) {
            BassFixWarning {
                model.bassFix.unlock(model)
                accepted = true
            }
        }
    }
}

#if os(iOS)
/// Settings › Experimental Settings.
struct ExperimentalSettingsView: View {
    var body: some View {
        Form {
            Section { HeadphonesColorEntry() } footer: {
                Text("For headphones that iPhone and Mac show in the wrong color.")
            }
            .auraRows()
            Section { BassFixEntry() } footer: {
                Text("Experiments that change the headphones themselves. Read the warning before you use them.")
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Experimental Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif

/// The warning: large and calm on a still, muted red, the risks first. The lines only fade in one after the other; no
/// moving aura, so it is not taken for one of the app's playful pages. It opens the page only after the sentence was typed exactly.
struct BassFixWarning: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nil: only read again, nothing to confirm.
    var onAccept: (() -> Void)?

    @State private var typed = ""
    @State private var appeared = false
    @FocusState private var focused: Bool

    /// The same in every language, to be typed exactly: spelling and capitals count.
    static let sentence = "I UNDERSTAND THESE RISKS"

    private var red: Color {
        scheme == .dark ? Color(red: 1, green: 0.45, blue: 0.42) : Color(red: 0.74, green: 0.13, blue: 0.15)
    }

    private var entry: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var confirmed: Bool { entry == Self.sentence }
    /// So far every letter is right.
    private var onTrack: Bool { Self.sentence.hasPrefix(entry) }

    /// A muted red over the system background: deeper at the top, where the sign is.
    private var background: some View {
        ZStack {
            Rectangle().fill(.background)
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.36, green: 0.07, blue: 0.09), Color(red: 0.15, green: 0.04, blue: 0.05)]
                           : [Color(red: 0.97, green: 0.80, blue: 0.79), Color(red: 0.99, green: 0.93, blue: 0.92)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    headline.modifier(entrance(0))
                    VStack(alignment: .leading, spacing: 20) {
                        point("exclamationmark.triangle.fill", "The risks", "Loud bass reaches the drivers up to 5 dB louder, and nobody knows the long-term effect. If the connection breaks while writing, the ear cups can differ until you repair them here. You do this without any guarantee.")
                            .modifier(entrance(1))
                        point("speaker.wave.3.fill", "What it does", "A limiter in the Max V3 TB holds back loud bass from −5 dB on and pulls the whole song down with it. The fix raises that limit to 0 dB, full level.")
                            .modifier(entrance(2))
                        point("memorychip.fill", "What is written", "16 of 960 bytes in the settings memory of both ear cups, in your headphones' own data. The firmware stays as it is.")
                            .modifier(entrance(3))
                        point("arrow.uturn.backward", "The way back", "“Restore the Factory Values” puts the original bytes back. FlyEQ keeps them, and you can save them as a file.")
                            .modifier(entrance(4))
                        point("magnifyingglass", "How we know", "We read the limiter from the firmware, compared it with nine other models and listened to different versions. So far on one pair of headphones.")
                            .modifier(entrance(5))
                        Link(destination: LimiterAnalysis.url) {
                            Label("Read the Whole Analysis", systemImage: "book")
                        }
                        .font(.app(.subheadline, weight: .demiBold))
                        .foregroundStyle(red)
                        .padding(.leading, 42)
                        .modifier(entrance(6))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 36)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Always in sight, so nobody looks for the way on; only the explanation scrolls.
            Rectangle().fill(red.opacity(0.3)).frame(height: 1)
            if onAccept != nil {
                confirmation
                    .padding(.horizontal, 28)
                    .padding(.top, 16)
                    .modifier(entrance(6))
            }
            buttons
        }
        .tint(red)
        #if os(iOS)
        .presentationBackground { background }
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 520, height: 740)
        #endif
        .background { background }
        .sensoryFeedback(.warning, trigger: appeared) { _, now in now }
        .onAppear { appeared = true }
    }

    private func entrance(_ index: Int) -> Entrance { Entrance(shown: appeared, index: index, still: reduceMotion) }

    /// Fades in and settles the last few points, line by line; with Reduce Motion only the fade.
    private struct Entrance: ViewModifier {
        let shown: Bool
        let index: Int
        let still: Bool

        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown || still ? 0 : 10)
                .animation(.smooth(duration: 0.45).delay(still ? 0 : 0.1 + Double(index) * 0.07), value: shown)
        }
    }

    // MARK: Parts

    private var headline: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 72, weight: .semibold))
                .foregroundStyle(red)
                .accessibilityHidden(true)
            Text("Warning")
                .font(.app(.largeTitle, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("This experiment changes your headphones, not only the app.")
                .font(.app(.title3))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(red)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.app(.headline, weight: .demiBold))
                Text(text).font(.app(.subheadline)).foregroundStyle(.primary.opacity(0.75))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var confirmation: some View {
        VStack(spacing: 10) {
            Text("To go on, type exactly this sentence:")
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
            Text(verbatim: Self.sentence)
                .font(.app(.title3, weight: .bold))
                .multilineTextAlignment(.center)
            TextField(text: $typed, prompt: Text("Type here")) { Text("Confirmation") }
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(.app(.body, weight: .demiBold))
                .multilineTextAlignment(.center)
                .autocorrectionDisabled()
                .focused($focused)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                #endif
                .onSubmit { if confirmed { accept() } }
                .padding(.vertical, 12)
                .padding(.horizontal, 18)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(red.opacity(confirmed ? 0.9 : focused ? 0.5 : 0.25), lineWidth: confirmed ? 2 : 1)
                }
            Text(onTrack ? "Spelling and capital letters have to match." : "Not quite: check spelling and capital letters.")
                .font(.app(.footnote, weight: onTrack ? .regular : .demiBold))
                .foregroundStyle(onTrack ? AnyShapeStyle(.secondary) : AnyShapeStyle(red))
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth(duration: 0.25), value: typed)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if onAccept == nil {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .prominentButton()
            } else {
                Button(role: .cancel) { dismiss() } label: { Text("Cancel").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glassButton()
                Button(action: accept) { Text("Continue").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .prominentButton()
                    .disabled(!confirmed)
            }
        }
        .font(.app(.body, weight: .demiBold))
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
    }

    private func accept() {
        focused = false
        onAccept?()
        dismiss()
    }
}
