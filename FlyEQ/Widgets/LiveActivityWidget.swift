import ActivityKit
import SwiftUI
import WidgetKit

/// The Live Activity: the active EQ in the Dynamic Island, and the user's own EQs to switch between.
struct FlyEQLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlyEQActivityAttributes.self) { context in
            LockScreenActivity(state: context.state)
                .activityBackgroundTint(Color(red: 0.07, green: 0.07, blue: 0.12).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        FlyMark(size: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(state.activeName ?? String(localized: "Kein eigener EQ"))
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .lineLimit(1)
                            Text(state.connected ? (state.deviceName ?? "") : String(localized: "Nicht verbunden"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    BatteryLine(state: state)
                        .padding(.trailing, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if !state.curve.isEmpty {
                            MiniCurve(curve: state.curve).frame(height: 26)
                        }
                        EQSwitcher(state: state)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                }
            } compactLeading: {
                if state.curve.isEmpty {
                    FlyMark(size: 18)
                } else {
                    MiniCurve(curve: state.curve, lineWidth: 1.6).frame(width: 30, height: 16)
                }
            } compactTrailing: {
                Text(state.activeName ?? "FlyEQ")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 64)
                    .foregroundStyle(flyAccent)
            } minimal: {
                FlyMark(size: 18)
            }
            .keylineTint(flyAccent)
        }
    }
}

/// Lock screen and notification banner.
private struct LockScreenActivity: View {
    let state: LiveEQState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                FlyMark(size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.activeName ?? String(localized: "Kein eigener EQ"))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(1)
                    Text(state.connected ? (state.deviceName ?? "") : String(localized: "Nicht verbunden"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if !state.curve.isEmpty {
                    MiniCurve(curve: state.curve).frame(width: 70, height: 26)
                }
                BatteryLine(state: state)
            }
            EQSwitcher(state: state)
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}
