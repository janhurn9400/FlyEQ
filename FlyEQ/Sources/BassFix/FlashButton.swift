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
    /// Measured, so the pill grows between two real widths. A list row on the iPhone jumps when its content only
    /// changes from "as wide as needed" to "as wide as possible"; for the same reason the row keeps its height.
    @State private var rowWidth: CGFloat = 0
    @State private var titleWidth: CGFloat = 0

    private var pillWidth: CGFloat { armed ? rowWidth : min(rowWidth, titleWidth + 40) }

    var body: some View {
        VStack(spacing: 10) {
            Button(action: tap) {
                ZStack {
                    label(title, symbol)
                        .font(.app(.subheadline, weight: .demiBold))
                        .fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                        .scaleEffect(armed ? 1.15 : 1)
                        .modifier(Turn(shown: !armed))
                    label(confirm, "exclamationmark.triangle.fill")
                        .font(.app(.title3, weight: .demiBold))
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 16)
                        .frame(width: rowWidth)
                        .scaleEffect(armed ? 1 : 0.85)
                        .modifier(Turn(shown: armed))
                }
                .lineLimit(1)
                .frame(width: pillWidth, height: armed ? 60 : 40)
                .background {
                    Capsule().fill(AppColor.card)
                    Capsule().fill(color).opacity(armed ? 1 : 0)
                }
                .clipShape(.capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(PressStyle())
            .opacity(enabled ? 1 : 0.45)
            .accessibilityLabel(Text(armed ? confirm : title))
            .frame(height: 60)
            ZStack(alignment: .top) {
                Text("The first tap only asks.")
                    .modifier(Turn(shown: !armed))
                    .accessibilityHidden(armed)
                VStack(spacing: 8) {
                    Text(note)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Cancel") { arm(false) }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                }
                .modifier(Turn(shown: armed))
                .allowsHitTesting(armed)
                .accessibilityHidden(!armed)
            }
            .font(.app(.footnote))
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .padding(.vertical, 6)
        .sensoryFeedback(.warning, trigger: armed) { _, now in now }
        .onChange(of: enabled) { if !enabled { arm(false) } }
        .task(id: armed) {
            guard armed else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { arm(false) }
        }
    }

    private func label(_ text: LocalizedStringKey, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(text)
        }
    }

    private func arm(_ on: Bool) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.2)) { armed = on }
    }

    /// One text leaves before the other comes, so they are never read on top of each other.
    private struct Turn: ViewModifier {
        let shown: Bool
        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .animation(shown ? .easeOut(duration: 0.2).delay(0.14) : .easeOut(duration: 0.12), value: shown)
        }
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }

    private func tap() {
        guard armed else {
            armedAt = .now
            arm(true)
            return
        }
        // A double tap is not two decisions.
        guard Date.now.timeIntervalSince(armedAt) > 0.6 else { return }
        arm(false)
        action()
    }
}
