import RaceKit
import SwiftUI

/// "What is wrong?" on the help page: a glowing card that opens up in its place, to write in it as large as in "Describe your
/// sound". The topics that fit come while typing.
struct WrongCard: View {
    @Binding var words: String
    @Binding var isOpen: Bool
    let examples: [String]
    let theme: PresetTheme
    let onPick: (HelpTopic) -> Void

    @State private var focused = false
    @State private var found: [HelpTopic] = []
    @State private var picked = 0

    private var typed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: isOpen ? 24 : 14) {
            if isOpen {
                HStack(alignment: .top, spacing: 12) {
                    LyricComposer(text: $words, focused: $focused, font: .app(.largeTitle, weight: .bold), label: String(localized: "What is wrong?"))
                    Button { close() } label: { Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.hierarchical) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Close")
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                }
                .transition(.blurReplace)
            } else {
                Text("Describe it in your own words")
                    .font(.app(.title2, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.blurReplace)
            }
            if typed.isEmpty {
                ExampleCarousel(examples: examples, onPick: isOpen ? { words = $0; focused = false } : nil).transition(.blurReplace)
            } else if !found.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This could fit").font(.app(.subheadline)).foregroundStyle(.secondary)
                    ForEach(found, id: \.self) { row($0).transition(.blurReplace) }
                }
                .transition(.blurReplace)
            } else if typed.count >= 3 {
                Text("Nothing here fits that yet. Say what happens and when, or look through the list.")
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.blurReplace)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: isOpen ? 250 : nil, alignment: .topLeading)
        .padding(isOpen ? 24 : 20)
        .background { AuraPanel(theme: theme) }
        .clipShape(.rect(cornerRadius: isOpen ? 32 : 26))
        .contentShape(.rect(cornerRadius: isOpen ? 32 : 26))
        .onTapGesture { if isOpen { focused = true } else { open() } }
        .accessibilityElement(children: isOpen ? .contain : .combine)
        .accessibilityAddTraits(isOpen ? [] : .isButton)
        .accessibilityAction { if !isOpen { open() } }
        // Once the fingers rest: the suggestions do not flicker with every letter.
        .task(id: typed) {
            if !typed.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { found = typed.count < 3 ? [] : HelpFinder.find(typed, limit: 3) }
        }
        .animation(.smooth, value: typed.isEmpty)
        .animation(.smooth, value: typed.count >= 3)
        .onChange(of: isOpen) { if !isOpen { focused = false } }
        .sensoryFeedback(.selection, trigger: picked)
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen)
    }

    private func open() {
        withAnimation(.smooth(duration: 0.55)) { isOpen = true }
        focused = true
    }

    private func close() {
        withAnimation(.smooth(duration: 0.45)) { isOpen = false; words = ""; found = [] }
    }

    private func row(_ topic: HelpTopic) -> some View {
        Button { picked += 1; focused = false; onPick(topic) } label: {
            HStack(spacing: 14) {
                Image(systemName: topic.symbol).font(.title3).foregroundStyle(.tint).frame(width: 30)
                Text(topic.title).font(.app(.headline)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .contentShape(.rect(cornerRadius: 20))
            .background { Color.clear.appGlass(.regular, in: RoundedRectangle(cornerRadius: 20)) }
        }
        .buttonStyle(.plain)
    }
}

/// The aura inside a card, calm enough for text on it.
private struct AuraPanel: View {
    let theme: PresetTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            AuraBlobs(theme: theme)
            (scheme == .dark ? Color.black : .white).opacity(scheme == .dark ? 0.35 : 0.45)
        }
    }
}
