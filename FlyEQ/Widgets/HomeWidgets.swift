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
}

struct FlyEQProvider: TimelineProvider {
    static let sample = LiveEQState(
        items: [LiveEQItem(id: "a", name: "Podcast"), LiveEQItem(id: "b", name: "Bass-Boost")],
        total: 2, activeID: "a", activeName: "Podcast",
        curve: (0..<LiveEQState.curvePoints).map { i in 3 * Float(exp(-pow((Double(i) - 18) / 3, 2))) + 1 },
        connected: true, deviceName: "cc ultimate", left: 82, right: 85, caseLevel: 60)

    func placeholder(in context: Context) -> FlyEQEntry { FlyEQEntry(date: .now, state: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (FlyEQEntry) -> Void) {
        completion(FlyEQEntry(date: .now, state: LiveEQStore.load() ?? (context.isPreview ? Self.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FlyEQEntry>) -> Void) {
        // The app reloads the timeline whenever battery or EQ change; nothing to schedule here.
        completion(Timeline(entries: [FlyEQEntry(date: .now, state: LiveEQStore.load())], policy: .never))
    }
}

/// Home screen (small, medium) and lock screen widget: battery and the active EQ; the medium size also switches.
struct FlyEQWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FlyEQWidget", provider: FlyEQProvider()) { entry in
            FlyEQWidgetView(entry: entry)
                .containerBackground(for: .widget) { FlyBackground() }
        }
        .configurationDisplayName("FlyEQ")
        .description("Akku deiner Earbuds und dein EQ. Mittelgroß: zwischen deinen eigenen EQs wechseln.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct FlyEQWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlyEQEntry

    var body: some View {
        if let state = entry.state {
            switch family {
            case .systemMedium: medium(state)
            case .accessoryRectangular: rectangular(state)
            default: small(state)
            }
        } else {
            VStack(spacing: 6) {
                FlyMark(size: 26)
                Text("FlyEQ öffnen")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
            }
            .foregroundStyle(.white)
        }
    }

    private func header(_ state: LiveEQState) -> some View {
        HStack(spacing: 6) {
            FlyMark(size: 18)
            Text(state.connected ? (state.deviceName ?? "FlyEQ") : String(localized: "Nicht verbunden"))
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func small(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(state)
            Spacer(minLength: 0)
            Text(state.activeName ?? "–")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .lineLimit(1)
            if !state.curve.isEmpty { MiniCurve(curve: state.curve).frame(height: 22) }
            BatteryLine(state: state)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                header(state)
                Spacer()
                BatteryLine(state: state, showsCase: true)
            }
            HStack(alignment: .center, spacing: 10) {
                Text(state.activeName ?? "–")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .lineLimit(1)
                if !state.curve.isEmpty { MiniCurve(curve: state.curve).frame(height: 26) }
            }
            Spacer(minLength: 0)
            if state.items.isEmpty {
                Text("Leg in FlyEQ einen eigenen EQ an, um hier zu wechseln.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                EQSwitcher(state: state, compact: true)
            }
        }
        .foregroundStyle(.white)
    }

    private func rectangular(_ state: LiveEQState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.activeName ?? "FlyEQ")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .lineLimit(1)
            if !state.curve.isEmpty { MiniCurve(curve: state.curve, lineWidth: 1.5).frame(height: 14) }
            BatteryLine(state: state)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
