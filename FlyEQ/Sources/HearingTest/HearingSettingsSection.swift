import RaceKit
import SwiftUI

/// Settings › Sound: the hearing compensation. It is no EQ: once taken, the test's result is worked into every EQ
/// automatically, so it lives here and not in the EQ lists.
struct HearingSettingsSection: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @State private var sheet: Bool?  // nil = closed, false = new test, true = adjust
    #endif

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
        } header: {
            Text("Sound")
        } footer: {
            Text(model.hearing == nil
                 ? "A short test finds the pitches you hear less well. FlyEQ then works a boost for them into every EQ."
                 : "Worked into every EQ automatically. EQs on the earbuds take it along when you save or update them.")
        }
        #if os(iOS)
        .sheet(item: Binding(get: { sheet.map(HearingSheet.init) }, set: { sheet = $0?.adjust })) { s in
            HearingTestView(test: HearingTest(model: model, adjust: s.adjust)) { sheet = nil }
        }
        #endif
    }

    private func open(adjust: Bool) {
        #if os(iOS)
        sheet = adjust
        #else
        MenuBarController.shared?.showHearingTest(adjust: adjust)
        #endif
    }
}

#if os(iOS)
private struct HearingSheet: Identifiable {
    let adjust: Bool
    var id: Bool { adjust }
}
#endif
