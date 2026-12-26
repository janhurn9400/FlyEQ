import RaceKit
import SwiftUI

/// Settings › Sound on the Max V3 TB: EQs play as much quieter as they need to stay below the headphones' music
/// limiter (`AppModel.cleanBass`). Nothing on the headphones changes.
struct CleanBassSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsOff = false
    #if os(macOS)
    @State private var showsData = false
    #endif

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
                #if os(iOS)
                NavigationLink {
                    LimiterDataView().auraPage()
                } label: {
                    SettingsIconLabel(title: "Raw Limiter Data", symbol: "number")
                }
                .disabled(!model.isReady)
                #else
                Button("Raw Limiter Data …") { showsData = true }
                    .disabled(!model.isReady)
                    .sheet(isPresented: $showsData) {
                        VStack(spacing: 0) {
                            LimiterDataView()
                            Divider()
                            HStack {
                                Spacer()
                                Button("Done") { showsData = false }.keyboardShortcut(.defaultAction)
                            }
                            .padding(14)
                        }
                        .frame(width: 460, height: 620)
                    }
                #endif
            } footer: {
                Text("Plays your EQs just quiet enough that the headphones do not have to hold back loud bass. Your EQs, shared EQs and factory presets stay as they are.")
            }
        }
    }
}

/// "4 dB quieter for clean bass", where an EQ is edited or imported; nothing when it needs no headroom.
struct CleanBassNote: View {
    @Environment(AppModel.self) private var model
    let bands: [PEQBand]
    let base: EQPreset?

    var body: some View {
        let db = Int(-model.headroom(bands: bands, base: base).rounded())
        if db >= 1 {
            Label("Plays \(db) dB quieter for clean bass", systemImage: "speaker.wave.1")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(db)))
                .animation(.smooth, value: db)
        }
    }
}
