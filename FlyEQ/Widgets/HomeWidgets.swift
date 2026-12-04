import SwiftUI
import WidgetKit

@main
struct FlyEQWidgets: WidgetBundle {
    var body: some Widget {
        FlyEQLiveActivity()
        FlyEQWidget()
    }
}

struct FlyEQEntry: TimelineEntry {
    let date: Date
    /// nil: the app has not written a state yet, or the App Group is missing (re-signed builds).
    let state: LiveEQState?
    /// When the app last wrote it: the battery is as fresh as the app's last contact with the buds.
    var savedAt: Date?
}

struct FlyEQProvider: TimelineProvider {
    static let sample = LiveEQState(
        items: [LiveEQItem(id: "a", name: "Podcast"), LiveEQItem(id: "b", name: "Bass-Boost")],
        total: 2, activeID: "a", activeName: "Podcast",
        curve: (0..<LiveEQState.curvePoints).map { i in 3 * Float(exp(-pow((Double(i) - 18) / 3, 2))) + 1 },
        connected: true, deviceName: "cc ultimate", left: 82, right: 85, caseLevel: 60)

    func placeholder(in context: Context) -> FlyEQEntry { FlyEQEntry(date: .now, state: Self.sample, savedAt: .now) }

    func getSnapshot(in context: Context, completion: @escaping (FlyEQEntry) -> Void) {
        let stored = LiveEQStore.load()
        completion(FlyEQEntry(date: .now, state: stored ?? (context.isPreview ? Self.sample : nil),
                              savedAt: stored == nil ? .now : LiveEQStore.savedAt()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FlyEQEntry>) -> Void) {
        // The app reloads the timeline whenever battery or EQ change; nothing to schedule here.
        let entry = FlyEQEntry(date: .now, state: LiveEQStore.load(), savedAt: LiveEQStore.savedAt())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// Home and lock screen widgets: battery, and the active EQ (medium size: switch between the user's own EQs).
struct FlyEQWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FlyEQWidget", provider: FlyEQProvider()) { entry in
            FlyEQWidgetView(entry: entry)
                .containerBackground(for: .widget) { FlyBackground() }
        }
        .configurationDisplayName("FlyEQ")
        .description("Dein EQ mit seiner Kurve; wechsle zwischen deinen eigenen EQs.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct FlyEQWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlyEQEntry

    var body: some View {
        if let state = entry.state {
            switch family {
            case .systemMedium: medium(state)
            case .accessoryCircular: circular(state)
            case .accessoryRectangular: rectangular(state)
            case .accessoryInline: inline(state)
            default: small(state)
            }
        } else if family == .accessoryInline {
            Text("FlyEQ öffnen")
        } else {
            VStack(spacing: 6) {
                FlyMark(size: 26)
                Text("FlyEQ öffnen")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                // Why there is nothing to show: helps when a signing service changed the App Groups.
                Text(LiveEQStore.group == nil ? String(localized: "Keine App Group") : String(localized: "Noch keine Daten"))
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
        }
    }

    private func name(_ state: LiveEQState) -> String {
        state.activeName ?? String(localized: "Kein eigener EQ")
    }

    private func curve(_ state: LiveEQState, lineWidth: CGFloat = 2.5) -> some View {
        MiniCurve(curve: state.curve.isEmpty ? Array(repeating: 0, count: LiveEQState.curvePoints) : state.curve,
                  lineWidth: lineWidth)
    }

    /// Small: the active EQ with its curve, arrows to step through the user's EQs.
    private func small(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                FlyMark(size: 18)
                Text(name(state))
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .lineLimit(1)
            }
            curve(state).frame(maxHeight: .infinity)
            if state.total > 1 {
                HStack {
                    StepButton(offset: -1)
                    Spacer()
                    Text("\((state.activeIndexInAll ?? 0) + 1)/\(state.total)")
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    StepButton(offset: 1)
                }
            }
        }
        .foregroundStyle(.primary)
    }

    /// Medium: name and curve, the user's EQs as buttons.
    private func medium(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                FlyMark(size: 18)
                Text(name(state))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(1)
            }
            curve(state).frame(maxHeight: .infinity)
            if state.items.isEmpty {
                Text("Leg in FlyEQ einen eigenen EQ an, um hier zu wechseln.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                EQSwitcher(state: state, compact: true, maxShown: 3)
            }
        }
        .foregroundStyle(.primary)
    }

    /// Lock screen, round: the curve.
    private func circular(_ state: LiveEQState) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            curve(state, lineWidth: 1.8).padding(.horizontal, 7).padding(.vertical, 14)
        }
    }

    private func rectangular(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name(state))
                .font(.system(.headline, design: .rounded, weight: .bold))
                .lineLimit(1)
            curve(state, lineWidth: 1.8).frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ state: LiveEQState) -> some View {
        Label(name(state), systemImage: "slider.vertical.3")
    }
}

/// Arrow that steps to the previous or next custom EQ.
private struct StepButton: View {
    let offset: Int

    var body: some View {
        Button(intent: StepEQIntent(offset: offset)) {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                .font(.caption.weight(.bold))
                .frame(width: 34, height: 26)
                .background(Capsule().fill(.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
