import RaceKit
import SwiftUI

/// The way into the search on the help page: a glowing card like the sheet it opens.
struct WrongCard: View {
    let words: String
    let examples: [String]
    let theme: PresetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Describe it in your own words")
                .font(.app(.title2, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            if words.isEmpty {
                ExampleCarousel(examples: examples)
            } else {
                Text(words).font(.app(.title3)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background { AuraPanel(theme: theme) }
        .clipShape(.rect(cornerRadius: 26))
        .contentShape(.rect(cornerRadius: 26))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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

/// "What is wrong?" in one's own words, written large like in "Describe your sound". The topics that fit come while typing.
struct WrongView: View {
    @Binding var words: String
    let examples: [String]
    let theme: PresetTheme
    let onPick: (HelpTopic) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var focused = false
    @State private var found: [HelpTopic] = []
    @State private var picked = 0

    private var typed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LyricComposer(text: $words, focused: $focused, font: .app(.largeTitle, weight: .bold), label: String(localized: "What is wrong?"))
                    if typed.isEmpty {
                        ExampleCarousel(examples: examples) { words = $0; focused = false }.transition(.blurReplace)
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
                            .transition(.blurReplace)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.smooth, value: found)
        .animation(.smooth, value: typed.isEmpty)
        .animation(.smooth, value: typed.count >= 3)
        // Once the fingers rest: the suggestions do not flicker with every letter.
        .task(id: typed) {
            if !found.isEmpty || !typed.isEmpty { try? await Task.sleep(for: .milliseconds(typed.isEmpty ? 0 : 250)) }
            guard !Task.isCancelled else { return }
            found = typed.count < 3 ? [] : HelpFinder.find(typed, limit: 3)
        }
        .onAppear { focused = words.isEmpty }
        .sensoryFeedback(.selection, trigger: picked)
        #if os(iOS)
        .presentationBackground { GlassAuraBackground(theme: theme) }
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 440, height: 600)
        .background { GlassAuraBackground(theme: theme) }
        #endif
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles").font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("What is wrong?").font(.app(.title3, weight: .demiBold))
                Text("Say it as you would tell a friend.").font(.app(.subheadline)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }.glassButton()
                #if os(macOS)
                .keyboardShortcut(.cancelAction)
                #endif
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private func row(_ topic: HelpTopic) -> some View {
        Button { picked += 1; onPick(topic) } label: {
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
