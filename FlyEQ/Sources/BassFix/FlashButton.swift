import SwiftUI

/// Writing takes two taps on the same button: small and quiet first, then it grows into a wide coloured one that says
/// what the second tap does. It shrinks back by itself when nothing follows.
struct FlashButton: View {
    let title: LocalizedStringKey
    let confirm: LocalizedStringKey
    /// Below the grown button: what the second tap does.
    let note: LocalizedStringKey
    let symbol: String
    let color: Color
    let action: () -> Void

    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var armed = false
    @State private var armedAt = Date.distantPast

    var body: some View {
        VStack(spacing: 10) {
            Button(action: tap) {
                HStack(spacing: 8) {
                    Image(systemName: armed ? "exclamationmark.triangle.fill" : symbol)
                        .contentTransition(.symbolEffect(.replace))
                    Text(armed ? confirm : title)
                        .contentTransition(.opacity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .font(.app(armed ? .title3 : .subheadline, weight: .demiBold))
                .foregroundStyle(armed ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 20)
                .padding(.vertical, armed ? 18 : 10)
                .frame(maxWidth: armed ? .infinity : nil)
                .background(armed ? color.opacity(0.85) : AppColor.card, in: .capsule)
                .appGlass(.regular.interactive(), in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.45)
            if armed {
                Text(note)
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                Button("Cancel") { armed = false }
                    .buttonStyle(.borderless)
                    .font(.app(.footnote, weight: .demiBold))
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.18), value: armed)
        .sensoryFeedback(.warning, trigger: armed) { _, now in now }
        .onChange(of: enabled) { if !enabled { armed = false } }
        .task(id: armed) {
            guard armed else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { armed = false }
        }
    }

    private func tap() {
        guard armed else {
            armedAt = .now
            armed = true
            return
        }
        // A double tap is not two decisions.
        guard Date.now.timeIntervalSince(armedAt) > 0.6 else { return }
        armed = false
        action()
    }
}
