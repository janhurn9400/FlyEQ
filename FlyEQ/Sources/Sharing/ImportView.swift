import RaceKit
import SwiftUI

/// Preview of a received preset in the same look as the share panel. Nothing is stored or sent before the
/// user confirms.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    let preset: SharedPreset
    var onDone: () -> Void

    var body: some View {
        let theme = PresetTheme.at(preset.theme)
        #if os(macOS)
        stack(theme)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        #else
        ScrollView {
            // Room below the grabber and beside the rounded corners, like the share panel.
            stack(theme).padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        #endif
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
                Text("Wird als eigener EQ gespeichert. Das Preset enthält nur EQ-Werte; FlyEQ prüft und begrenzt sie vor dem Senden.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if !preset.matchesChip {
                    Label("Erstellt für \(preset.chip). Auf deinen Earbuds kann es anders klingen.", systemImage: "exclamationmark.triangle")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                } else if preset.base != nil {
                    Text("Die Basis ist eine Werks-Abstimmung und kann auf anderen Earbuds anders klingen.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 6)

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button(role: .cancel) { onDone() } label: {
                        Text("Abbrechen").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    Button {
                        model.importPreset(preset)
                        onDone()
                    } label: {
                        Text("Hinzufügen").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    Button {
                        let id = model.importPreset(preset)
                        model.applyCustom(id)
                        onDone()
                    } label: {
                        Label("Anhören", systemImage: "play.fill")
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.canWrite)
                }
                .controlSize(.large)
                .font(.app(.body, weight: .demiBold))
                .lineLimit(1)
                // Plain text colour on the glass, like the share buttons: the accent blue is hard to read on the aura.
                .foregroundStyle(.primary)
            }
            if model.canUseSlots {
                Menu {
                    ForEach(model.slots) { slot in
                        Button(model.slotTitle(slot)) {
                            let id = model.importPreset(preset)
                            model.requestSave(id, to: slot.index)
                            onDone()
                        }
                    }
                } label: {
                    Label("Hinzufügen und auf den Buds speichern", systemImage: "arrow.down.to.line")
                        .font(.app(.callout, weight: .demiBold))
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
            }
        }
    }
}
