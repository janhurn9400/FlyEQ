import RaceKit
import SwiftUI

/// Settings › Sound: the hearing compensation. It is no EQ: once taken, the test's result is worked into every EQ
/// automatically, so it lives here and not in the EQ lists.
struct HearingSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            if let hearing = model.hearing {
                Toggle(isOn: Binding(get: { hearing.enabled }, set: { model.hearing?.enabled = $0 })) {
                    Label("Hearing Compensation", systemImage: "ear.badge.waveform")
                }
                .disabled(!model.canUseHearing)
                LabeledContent {
                    Slider(value: Binding(get: { hearing.strength }, set: { model.hearing?.strength = $0 }),
                           in: 0...1, step: 0.1)
                        .frame(maxWidth: 200)
                } label: {
                    Text("Strength \(Int((hearing.strength * 100).rounded())) %")
                }
                .disabled(!hearing.enabled || !model.canUseHearing)
                Button("Adjust or Retake …") { open(adjust: true) }
            } else {
                Button("Hearing Test …") { open(adjust: false) }
                    .disabled(!model.canUseHearing)
            }
            Button("Find My Sound …") { SoundFinder.open(model) }
                .disabled(!model.canUseHearing || model.customEQs.count >= 30)
        } header: {
            Text("Sound")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.hearing == nil
                     ? "A short test finds the pitches you hear less well. FlyEQ then works a boost for them into every EQ."
                     : "Worked into every EQ automatically. EQs on the earbuds take it along when you save or update them.")
                Text("Find My Sound compares two versions of your music at a time and makes an EQ from what you like.")
            }
        }
    }

    private func open(adjust: Bool) {
        #if os(iOS)
        model.hearingTestSheet = HearingSheet(adjust: adjust)
        #else
        MenuBarController.shared?.showHearingTest(adjust: adjust)
        #endif
    }
}

#if os(iOS)
/// The open hearing test (iOS). Presented from the app's root view, not from the settings row: the settings list
/// rebuilds its rows when the test starts or the result arrives (and on rotation), and a sheet attached to a row
/// closed with it.
struct HearingSheet: Identifiable {
    let adjust: Bool
    var id: Bool { adjust }
}

extension View {
    func hearingTestSheet(_ model: AppModel) -> some View {
        sheet(item: Binding(get: { model.hearingTestSheet }, set: { model.hearingTestSheet = $0 })) { s in
            HearingTestView(test: HearingTest(model: model, adjust: s.adjust)) { model.hearingTestSheet = nil }
        }
    }
}
#endif
