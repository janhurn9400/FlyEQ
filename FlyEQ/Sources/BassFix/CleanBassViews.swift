import RaceKit
import SwiftUI

/// On the Bass Fix page (Max V3 TB): EQs play as much quieter as they need to stay below the headphones' music
/// limiter (`AppModel.cleanBass`). Nothing on the headphones changes.
struct CleanBassSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsOff = false

    /// How much louder what plays now gets when the switch goes off (dB).
    private var louder: Double {
        guard case .custom(let id) = model.eqChoice, let eq = model.customEQ(id) else { return 0 }
        return -model.headroom(bands: eq.bands, base: eq.base)
    }

    var body: some View {
        if model.canUseCleanBass {
            Section {
                Toggle(isOn: Binding(get: { model.cleanBass }, set: { on in
                    if !on, louder >= 3 { confirmsOff = true } else { model.setCleanBass(on) }
                })) {
                    Label("Clean Bass", systemImage: "speaker.wave.2.fill")
                }
                .confirmationDialog("Turn Off Clean Bass?", isPresented: $confirmsOff) {
                    Button("Turn Off") { model.setCleanBass(false) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This EQ gets about \(Int(louder.rounded())) dB louder right away. Turn the volume down first.")
                }
                let old = model.slotsWithOldTuning.filter { model.slotLevelChanged($0.eq) }
                if !old.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(old.count) EQs on the earbuds were saved at another level. Without FlyEQ they play it that way.")
                            .font(.app(.footnote))
                            .foregroundStyle(.secondary)
                        Button("Update Earbuds") { model.updateSlotsForTuning() }
                            .font(.app(.footnote, weight: .demiBold))
                            .buttonStyle(.borderless)
                            .disabled(model.pendingSlot != nil)
                    }
                    .transition(.opacity)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Plays your EQs just quiet enough that the headphones do not have to hold back loud bass. Your EQs, shared EQs and factory presets stay as they are.")
                    // Still the factory limit: that costs a lot of loudness.
                    if (model.musicLimit ?? 0) < -1 {
                        Text("Without the Bass Fix your EQs get much quieter this way.")
                    }
                }
            }
        }
    }
}

/// "Plays 4 dB quieter for clean bass", where an EQ is edited or imported. An EQ that needs no headroom says so, or it
/// looks as if Clean Bass did nothing. Nothing while Clean Bass is off or the EQ's base is not known.
struct CleanBassNote: View {
    @Environment(AppModel.self) private var model
    let bands: [PEQBand]
    let base: EQPreset?

    var body: some View {
        if model.headroomLimit != nil, base.map({ model.stockCurves[$0] != nil }) ?? true {
            let db = Int(-model.headroom(bands: bands, base: base).rounded())
            // The bass fix was written, but the headphones use it only after a restart: what will play then.
            let later = model.headroomAfterRestart(bands: bands, base: base).map { Int(-$0.rounded()) }.flatMap { $0 == db ? nil : $0 }
            let text: LocalizedStringKey = if let later { "Plays \(db) dB quieter for clean bass, \(later) dB once the headphones were restarted" }
                else if db >= 1 { "Plays \(db) dB quieter for clean bass" }
                else { "Clean Bass is on, this EQ needs no reduction" }
            Label(text, systemImage: db >= 1 ? "speaker.wave.1" : "speaker.wave.2")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(db)))
                .animation(.smooth, value: db)
                .animation(.smooth, value: later)
                .geometryGroup()   // moves with the page as one piece
        }
    }
}
