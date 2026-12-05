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
                Picker("Welches Modell hast du?", selection: $choice) {
                    Text("Auswählen …").tag("")
                    ForEach(candidates) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("Weiß ich nicht").tag(CloneModels.unknown)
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
            return String(localized: "Laut Community: \(list). Landet nur im Bericht.")
        }
        return String(localized: "Modelle mit diesem Chip, wie die AirReps-Community sie auflistet. Deine Auswahl landet nur im Diagnose-Bericht und hilft beim Einordnen; sie schaltet nichts frei. Wenn du unsicher bist, nimm „Weiß ich nicht“.")
    }

    static func label(_ f: CloneModel.Feature) -> String {
        switch f {
        case .eq: String(localized: "EQ-Presets")
        case .customEQ: String(localized: "eigener EQ auf den Earbuds")
        case .anc: String(localized: "Noise Control")
        case .touch: String(localized: "Touch-Steuerung")
        case .pressureSensitivity: String(localized: "Druck-Empfindlichkeit")
        case .headTracking: String(localized: "Head Tracking")
        case .ancBalance: String(localized: "ANC-Abgleich links/rechts")
        }
    }
}
