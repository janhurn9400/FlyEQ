import RaceKit
import SwiftUI

/// Preview of a received preset in the same look as the share panel. Nothing is stored or sent before the
/// user confirms.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    /// As received.
    let original: SharedPreset
    /// What an EQ text import left out or changed.
    var note: String? = nil
    var onDone: () -> Void
    /// The list is full: pick an EQ to delete, then the preset is added.
    @State private var makeRoom = false
    /// The preset plays on the earbuds, live only and not in the list yet.
    @State private var listening = false
    /// Off by default: the EQ comes as it was made, the adapted version is there to try.
    @State private var adapts = false

    init(preset: SharedPreset, note: String? = nil, onDone: @escaping () -> Void) {
        original = preset
        self.note = note
        self.onDone = onDone
    }

    /// The EQ carried over to the user's earbuds, nil when that is not possible or not needed.
    private var adapted: SharedPreset? {
        guard model.hasProfile, model.otherModel(original) != nil else { return nil }
        return original.adapted(bands: original.displayBands, toModel: model.myModel, stock: model.stockCurves)
    }

    /// What is shown and added.
    private var preset: SharedPreset { adapts ? adapted ?? original : original }

    var body: some View {
        content
            .makeRoom($makeRoom) { add() }
            // Closed without adding: what played before plays again.
            .onDisappear { stopListening() }
            .onChange(of: original) { stopListening() }
            .onChange(of: adapts) { if listening { model.previewTunerLive(CustomEQ(preset)) } }
    }

    @ViewBuilder private var content: some View {
        let theme = PresetTheme.at(preset.theme)
        #if os(macOS)
        stack(theme)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        #else
        ScrollView {
            // Room below the grabber and beside the rounded corners, like the share panel.
            stack(theme).padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 24)
                .fittedSheet()
        }
        .scrollIndicators(.hidden)
        #endif
    }

    /// Adds it to the list; one being listened to goes on playing. With the list full, asks first which EQ makes room.
    private func add() {
        guard model.hasProfile else { return }
        guard model.canAddEQ else {
            makeRoom = true
            return
        }
        if let id = model.importPreset(preset), listening {
            listening = false
            model.endPreview()
            model.applyCustom(id)
        }
        onDone()
    }

    /// Plays the preset live (RAM only), or what played before again. Nothing is stored.
    private func toggleListening() {
        if listening { return stopListening() }
        guard !model.isBusyWithEarbuds else { return }  // Find My Sound or a hearing test is playing
        model.previewTunerLive(CustomEQ(preset))
        listening = true
    }

    private func stopListening() {
        guard listening else { return }
        listening = false
        model.endPreview()
        model.restore(model.eqChoice)
    }

    /// Where it was made and what that means here: the curve adds to a factory tuning, so it sounds as intended only on
    /// the same tuning.
    private var originNote: String? {
        let device = original.origin?.device
        switch original.tuningMatch(stock: model.stockCurves) {
        case .flat:
            return device.map { String(localized: "Made on \($0).") }
        case .same:
            return String(localized: "Made on \(device ?? ""), earbuds like yours: it sounds as intended.")
        case .different:
            return String(localized: "Made on \(device ?? ""), earbuds tuned differently from yours: same character, not quite the same sound.")
        case .unknown:
            return device.map { String(localized: "Made on \($0). It builds on a factory tuning and may sound different on other earbuds.") }
                ?? String(localized: "The base is a factory tuning and may sound different on other earbuds.")
        }
    }

    /// Made on another model: said clearly, with the choice to hear it adapted. Adding it as it is stays one tap away.
    private func mismatch(_ other: CloneModel) -> some View {
        let mine = CloneModels.model(id: model.myModel)?.name ?? model.deviceName
        let adapted = adapted
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppColor.warn)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Made for the \(other.name)").font(.app(.subheadline, weight: .demiBold))
                    Text(warning(other, mine: mine))
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if adapted != nil {
                Divider()
                Toggle(isOn: $adapts.animation(.smooth)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Adapt to My Earbuds").font(.app(.subheadline, weight: .demiBold))
                        Text("Balances the different factory tunings. An estimate: let your ears decide.")
                            .font(.app(.footnote))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.warn.opacity(0.12), in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func warning(_ other: CloneModel, mine: String) -> String {
        if original.base == SharedPreset.standardPreset.rawValue {
            // Its curve sits on the standard tuning, and every pair brings its own.
            return String(localized: "On your \(mine) it keeps its character, but will not sound exactly the same.")
        }
        if other.headphones != (CloneModels.model(id: model.myModel)?.headphones == true) {
            return String(localized: "Headphones and in-ears need very different EQs: on your \(mine) it can sound clearly off.")
        }
        return String(localized: "On your \(mine) it may sound different.")
    }

    private func stack(_ theme: PresetTheme) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                PosterHeader(preset: preset)
                Text(preset.name)
                    .font(.custom("AvenirNext-Bold", size: 26))
                    .multilineTextAlignment(.center)
                PosterSubtitle(preset: preset)
                PosterCurve(bands: preset.displayBands, theme: theme)
                    .frame(height: 70)
                    .padding(.vertical, 4)
                Text("Saved as a custom EQ. The preset contains only EQ values; FlyEQ checks and limits them before sending.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.hasProfile {
                    Label("Connect your earbuds first, then open it again: FlyEQ keeps EQs per pair of earbuds.",
                          systemImage: model.budsSymbol)
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !preset.matchesChip {
                    Label("Made for \(preset.chip). It may sound different on your earbuds.", systemImage: "exclamationmark.triangle")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                } else if let other = model.otherModel(original) {
                    mismatch(other)
                } else if let note {
                    Label(note, systemImage: "text.badge.checkmark")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let note = originNote {
                    Label(note, systemImage: CloneModels.model(id: original.origin?.model)?.symbol ?? model.budsSymbol)
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let eq = CustomEQ(preset)
                CleanBassNote(bands: eq.bands, base: eq.base)
            }
            .padding(.bottom, 6)

            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button(role: .cancel) { onDone() } label: {
                        Text("Cancel").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    Button {
                        toggleListening()
                    } label: {
                        Label(listening ? String(localized: "Stop Listening") : String(localized: "Listen"),
                              systemImage: listening ? "stop.fill" : "play.fill")
                            .contentTransition(.symbolEffect(.replace))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .disabled(!listening && !model.canUseHearing)
                    Button {
                        add()
                    } label: {
                        Text("Add")
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                    .disabled(!model.hasProfile)
                }
                .controlSize(.large)
                .font(.app(.body, weight: .demiBold))
                .lineLimit(1)
                // Plain text colour on the glass, like the share buttons: the accent blue is hard to read on the aura.
                .foregroundStyle(.primary)
            }
        }
    }
}
