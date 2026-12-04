import AppIntents
import SwiftUI
import WidgetKit

/// Accent of the app (light blue, readable on the dark aura).
let flyAccent = Color(red: 0.56, green: 0.76, blue: 1.0)

/// Background shared by the widgets: a violet-blue glow like the app's aura, on a dark base or, in light mode,
/// on bright frosted white.
struct FlyBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            dark ? Color(red: 0.07, green: 0.07, blue: 0.12) : Color(red: 0.97, green: 0.97, blue: 0.99)
            RadialGradient(colors: [Color(red: 0.42, green: 0.32, blue: 0.95).opacity(dark ? 0.55 : 0.3), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 220)
            RadialGradient(colors: [Color(red: 0.1, green: 0.6, blue: 0.85).opacity(dark ? 0.4 : 0.25), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 200)
        }
    }
}

/// Accent for text and fills: the light blue on dark, the app's deeper blue on light backgrounds.
struct AccentStyle {
    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? flyAccent : Color(red: 0.2, green: 0.45, blue: 0.95)
    }
}

/// The active curve as a small line, centred on 0 dB.
struct MiniCurve: View {
    let curve: [Float]
    var lineWidth: CGFloat = 2

    var body: some View {
        Canvas { ctx, size in
            guard curve.count > 1 else { return }
            let peak = max(6, CGFloat(curve.map { abs($0) }.max() ?? 0))
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: CGFloat(i) / CGFloat(curve.count - 1) * size.width,
                        y: size.height / 2 - CGFloat(curve[i]) / peak * (size.height / 2 - lineWidth))
            }
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: size.height / 2))
            zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(zero, with: .color(.primary.opacity(0.2)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            var line = Path()
            for i in curve.indices { i == 0 ? line.move(to: pt(i)) : line.addLine(to: pt(i)) }
            ctx.stroke(line, with: .linearGradient(Gradient(colors: [flyAccent, Color(red: 0.75, green: 0.55, blue: 1)]),
                                                   startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// One custom EQ as a tappable capsule; the active one is filled.
struct EQChip: View {
    let item: LiveEQItem
    let active: Bool
    var compact = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(intent: SelectEQIntent(eqID: item.id)) {
            Text(item.name)
                .font(.system(compact ? .caption2 : .caption, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(active ? (scheme == .dark ? Color.black : .white) : .primary)
                .padding(.horizontal, compact ? 8 : 10)
                .padding(.vertical, compact ? 5 : 7)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(active ? AnyShapeStyle(AccentStyle.color(scheme)) : AnyShapeStyle(.primary.opacity(0.1))))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// The EQs to switch between: capsules, with arrows when there are more EQs than fit.
struct EQSwitcher: View {
    let state: LiveEQState
    var compact = false
    /// Fewer chips where space is short (the medium widget); the arrows step through the rest.
    var maxShown = LiveEQState.maxItems

    private var shown: [LiveEQItem] {
        guard state.items.count > maxShown else { return state.items }
        let i = state.activeIndex ?? 0
        let start = max(0, min(i, state.items.count - maxShown))
        return Array(state.items[start..<start + maxShown])
    }

    var body: some View {
        HStack(spacing: 6) {
            if state.total > shown.count { arrow(-1, "chevron.left") }
            ForEach(shown) { EQChip(item: $0, active: $0.id == state.activeID, compact: compact) }
            if state.total > shown.count { arrow(1, "chevron.right") }
        }
    }

    private func arrow(_ offset: Int, _ symbol: String) -> some View {
        Button(intent: StepEQIntent(offset: offset)) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 26)
        }
        .buttonStyle(.plain)
    }
}

/// Left / right (and case) battery, compact.
struct BatteryLine: View {
    let state: LiveEQState
    var showsCase = false

    var body: some View {
        HStack(spacing: 8) {
            level("L", state.left)
            level("R", state.right)
            if showsCase { level(String(localized: "Case"), state.caseLevel) }
        }
        .font(.system(.caption, design: .rounded, weight: .semibold))
        .monospacedDigit()
    }

    @ViewBuilder private func level(_ label: String, _ value: Int?) -> some View {
        HStack(spacing: 3) {
            Text(label).foregroundStyle(.secondary)
            Text(value.map { "\($0)%" } ?? "–")
                .foregroundStyle(color(value))
        }
    }

    private func color(_ value: Int?) -> Color {
        guard let value else { return .secondary }
        return value <= 15 ? .red : value <= 30 ? .orange : .primary
    }
}

/// The app's mark: bars of an equaliser.
struct FlyMark: View {
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: "chart.bar.xaxis")
            .font(.system(size: size * 0.7, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28)
                .fill(LinearGradient(colors: [Color(red: 0.35, green: 0.55, blue: 1), Color(red: 0.6, green: 0.4, blue: 1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
    }
}
