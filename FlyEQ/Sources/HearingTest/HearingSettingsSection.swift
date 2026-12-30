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
                    Label("Personal Tuning", systemImage: "ear.badge.waveform")
                }
                .disabled(!model.canUseHearing)
                LabeledContent {
                    Slider(value: Binding(get: { hearing.strength }, set: { model.hearing?.strength = $0 }),
                           in: 0...1, step: 0.1)
                        .dragFeedback(hearing.strength) { _, new in abs(new - HearingProfile.defaultStrength) < 0.01 }
                        .frame(maxWidth: 200)
                } label: {
                    Text("Strength \(Int((hearing.strength * 100).rounded())) %")
                }
                .disabled(!hearing.enabled || !model.canUseHearing)
                let old = model.slotsWithOldTuning.filter { ($0.eq.slotHearing ?? []) != model.hearingBands }
                if !old.isEmpty {
                    // Switching or changing the tuning leaves the slots on the buds as they were written; without
                    // the app they keep playing the old one.
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(old.count) EQs on the earbuds still have the previous Personal Tuning. Without FlyEQ they play it that way.")
                            .font(.app(.footnote))
                            .foregroundStyle(.secondary)
                        Button("Update Earbuds") { model.updateSlotsForTuning() }
                            .font(.app(.footnote, weight: .demiBold))
                            .buttonStyle(.borderless)
                            .disabled(model.pendingSlot != nil)
                    }
                    .transition(.opacity)
                }
                Button { open(adjust: true) } label: { row("Adjust or Retake …", "ear") }
                    .zoomSource("hearing.settings")
            } else {
                Button { open(adjust: false) } label: { row("Hearing Test …", "ear") }
                    .disabled(!model.canUseHearing)
                    .zoomSource("hearing.settings")
            }
            Button { SoundFinder.open(model, from: "sound.settings") } label: { row("Find My Sound …", "music.note.list") }
                .disabled(!model.canUseHearing)
                .zoomSource("sound.settings")
            #if os(iOS)
            // Only the history and intro of "Describe your sound"; describing itself starts in an EQ's editor.
            NavigationLink {
                Form { DescribeTunerSection() }
                    .formStyle(.grouped)
                    .auraPage()
                    .navigationTitle("Your Descriptions")
                    .navigationBarTitleDisplayMode(.inline)
            } label: { row("Your Descriptions", "clock.arrow.circlepath") }
            #endif
        } header: {
            Text("Sound")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !model.canUseHearing {
                    Text(model.isReady ? "These earbuds can't play the hearing test or Find My Sound yet."
                                       : "Connect your earbuds for the hearing test and Find My Sound.")
                }
                Text(model.hearing == nil
                     ? "A short test finds the pitches you hear less well. FlyEQ then works a boost for them into every EQ."
                     : "Worked into every EQ automatically. EQs on the earbuds take it along when you save or update them.")
                Text("Find My Sound compares two versions of your music at a time and makes an EQ from what you like.")
            }
        }
    }

    @ViewBuilder private func row(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        #if os(iOS)
        SettingsIconLabel(title: title, symbol: symbol)
        #else
        Text(title)
        #endif
    }

    private func open(adjust: Bool) {
        #if os(iOS)
        model.sheetSource = "hearing.settings"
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
            HearingTestView(test: Self.makeTest(model, adjust: s.adjust)) { model.hearingTestSheet = nil }
                .zoomed(from: model.sheetSource)
        }
        #if DEBUG
        // Screenshot hook: `-showHearingResult` opens the test on a sample result after launch.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-showHearingResult") else { return }
            try? await Task.sleep(for: .seconds(2))
            model.hearingTestSheet = HearingSheet(adjust: false)
        }
        #endif
    }

    private static func makeTest(_ model: AppModel, adjust: Bool) -> HearingTest {
        let test = HearingTest(model: model, adjust: adjust)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-showHearingResult") { test.showSample() }
        #endif
        return test
    }
}
#endif
