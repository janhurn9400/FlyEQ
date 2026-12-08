import RaceKit
import SwiftUI

/// "Welches Modell hast du?" from the community table (`CloneModels`): the models that use the detected chip (or the
/// detection guess), plus "Weiß ich nicht". The choice is kept per key (chip family or guess) and only goes into the
/// diagnostics report; it never unlocks anything. Android: `ModelPicker` in UnknownDevices.kt, same keys.
struct ModelPicker: View {
    let key: String
    let candidates: [CloneModel]
    @AppStorage private var choice: String

    init(key: String, candidates: [CloneModel]) {
        self.key = key
        self.candidates = candidates
        _choice = AppStorage(wrappedValue: "", ModelPicker.defaultsKey(key))
    }

    static func defaultsKey(_ key: String) -> String { "cloneModel.\(key)" }

    /// The stored choice for the report (an id or `unknown`), nil when the user did not pick.
    static func report(key: String?) -> ModelReport? {
        guard let key, let id = UserDefaults.standard.string(forKey: defaultsKey(key)), !id.isEmpty else { return nil }
        return CloneModels.report(id: id)
    }

    var body: some View {
        if !candidates.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Picker("Which model do you have?", selection: $choice) {
                    Text("Choose …").tag("")
                    ForEach(candidates) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("I don't know").tag(CloneModels.unknown)
                }
                .pickerStyle(.menu)
                Text(footnote)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footnote: String {
        if let m = CloneModels.model(id: choice), !m.features.isEmpty {
            let list = m.features.map(Self.label).formatted(.list(type: .and))
            return String(localized: "According to the community: \(list). Only goes into the report.")
        }
        return String(localized: "Models with this chip, as the AirReps community lists them. Your choice goes into the diagnostics report and the EQs you share, and filters the gallery; it unlocks nothing. If you are not sure, pick “I don't know”.")
    }

    static func label(_ f: CloneModel.Feature) -> String {
        switch f {
        case .eq: String(localized: "EQ presets")
        case .customEQ: String(localized: "custom EQ on the earbuds")
        case .anc: String(localized: "Noise Control")
        case .touch: String(localized: "touch controls")
        case .pressureSensitivity: String(localized: "pressure sensitivity")
        case .headTracking: String(localized: "Head Tracking")
        case .ancBalance: String(localized: "ANC balance left/right")
        }
    }
}
