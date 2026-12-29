import RaceKit
import SwiftUI

/// "Welches Modell hast du?" from the community table (`CloneModels`): the models that use the detected chip (or the
/// detection guess), plus "I don't know". The choice is kept per key (chip family or guess) and goes into the
/// diagnostics report; the only thing it unlocks is the live custom EQ on a model marked `liveEQ` (confirmed by a
/// tester, e.g. the Max V3 TB). Android: `ModelPicker` in UnknownDevices.kt, same keys.
struct ModelPicker: View {
    let key: String
    let candidates: [CloneModel]
    /// The model the buds give away themselves (`CloneModels.detect`); used while the user has not picked one.
    let detected: CloneModel?
    @AppStorage private var choice: String
    @Environment(AppModel.self) private var model: AppModel?

    init(key: String, candidates: [CloneModel], detected: CloneModel? = nil) {
        self.key = key
        self.candidates = candidates
        self.detected = detected
        _choice = AppStorage(wrappedValue: "", ModelPicker.defaultsKey(key))
    }

    /// The device profile shown: earbuds with the same chip can be different models, so the choice is kept per
    /// profile. Huilian buds (the unknown-earbuds report) have no profile and keep one choice.
    nonisolated(unsafe) static var profile: UUID?

    static func defaultsKey(_ key: String) -> String {
        guard key != "huilian", let profile else { return "cloneModel.\(key)" }
        return "cloneModel.\(key)@\(profile.uuidString)"
    }

    /// The stored choice for the report (an id or `unknown`), nil when the user did not pick.
    static func report(key: String?) -> ModelReport? {
        guard let key, let id = UserDefaults.standard.string(forKey: defaultsKey(key)), !id.isEmpty else { return nil }
        return CloneModels.report(id: id)
    }

    var body: some View {
        if !candidates.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Picker("Which model do you have?", selection: $choice.animation(.smooth)) {
                    if let detected {
                        Text("\(detected.name) (recognised)").tag("")
                    } else {
                        Text("Choose …").tag("")
                    }
                    ForEach(candidates) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("I don't know").tag(CloneModels.unknown)
                }
                .pickerStyle(.menu)
                .onChange(of: choice) { withAnimation(.smooth) { model?.modelChoices += 1 } }
                Text(footnote)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footnote: String {
        if let m = CloneModels.model(id: choice.isEmpty ? detected?.id : choice), !m.features.isEmpty {
            let list = m.features.map(Self.label).formatted(.list(type: .and))
            return String(localized: "According to the community: \(list).")
        }
        return String(localized: "Models with this chip, as the AirReps community lists them. Your choice goes into the diagnostics report and the EQs you share, and filters the gallery. Only on a model whose custom EQ testers confirmed does it also turn custom EQs on. If you are not sure, pick “I don't know”.")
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

/// Asked once where the model matters (sharing, the gallery's "My Earbuds"), and only when the chip fits more than one
/// model: a single one is taken without asking. Gone once answered ("I don't know" counts); Settings can change it.
struct ModelQuestion: View {
    @Environment(AppModel.self) private var model
    /// Called after an answer, so the caller can use the model right away.
    var onAnswer: () -> Void = {}

    var body: some View {
        if let q = model.modelQuestion {
            Question(key: q.key, candidates: q.candidates, onAnswer: onAnswer)
        }
    }

    private struct Question: View {
        let candidates: [CloneModel]
        let onAnswer: () -> Void
        @Environment(AppModel.self) private var model
        @AppStorage private var choice: String

        init(key: String, candidates: [CloneModel], onAnswer: @escaping () -> Void) {
            self.candidates = candidates
            self.onAnswer = onAnswer
            _choice = AppStorage(wrappedValue: "", ModelPicker.defaultsKey(key))
        }

        var body: some View {
            if choice.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: model.budsSymbol)
                        .font(.title3)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Which model do you have?")
                            .font(.app(.subheadline, weight: .demiBold))
                        Text("Your chip is used in several models. Shared EQs then say which earbuds they were made on, and the gallery finds EQs for yours.")
                            .font(.app(.footnote))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Menu {
                            ForEach(candidates) { m in Button(m.name) { answer(m.id) } }
                            Divider()
                            Button("I don't know") { answer(CloneModels.unknown) }
                        } label: {
                            Text("Choose …").font(.app(.footnote, weight: .demiBold))
                        }
                        .fixedSize()
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary.opacity(0.7), in: .rect(cornerRadius: 16, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }

        private func answer(_ id: String) {
            withAnimation(.smooth) {
                choice = id
                model.modelChoices += 1
            }
            onAnswer()
        }
    }
}
