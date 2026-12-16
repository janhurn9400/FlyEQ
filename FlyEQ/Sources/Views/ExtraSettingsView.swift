import RaceKit
import SwiftUI

/// Settings the earbuds report that FlyEQ shows but cannot change yet (`ExtraSetting`, names from Flycc's lists via
/// AirReps Studio). Plain rows, no controls: each write is tested on a real model before it is unlocked.
struct ExtraSettingsSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let readings = model.extraReadings
        ForEach([ExtraSetting.Group.controls, .features, .headphones], id: \.self) { group in
            let rows = readings.filter { $0.setting.group == group }
            if !rows.isEmpty {
                Section {
                    ForEach(rows, id: \.setting) { r in
                        LabeledContent(L(r.setting.title), value: Self.text(r.value))
                    }
                } header: {
                    Text(Self.header(group))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if group == .controls {
                            // S705 test 2026-12-16: the stored press-and-hold bytes did not change the press while
                            // the buds were connected to a Mac; the Apple side (AACP) decides.
                            Text("Stored by the earbuds for the Flycc app. While they are connected to an iPhone, iPad or Mac, what a press does follows that device's Bluetooth settings.")
                        }
                        if group == lastGroup(readings) {
                            Text("Shown as the earbuds report them. FlyEQ can't change these yet: each setting is tested on real earbuds first.")
                        }
                    }
                }
                .auraRows()
            }
        }
    }

    private func lastGroup(_ readings: [ExtraReading]) -> ExtraSetting.Group? {
        [ExtraSetting.Group.headphones, .features, .controls].first { g in readings.contains { $0.setting.group == g } }
    }

    static func header(_ g: ExtraSetting.Group) -> String {
        switch g {
        case .controls: String(localized: "Controls")
        case .features: String(localized: "Features")
        case .headphones: String(localized: "Headphones")
        }
    }

    static func text(_ v: ExtraReading.Value) -> String {
        switch v {
        case .on: String(localized: "On")
        case .off: String(localized: "Off")
        case .named(let n): L(n)
        case .percent(let p): "\(p) %"
        case .raw(let r): String(localized: "Value \(r)")
        }
    }
}
