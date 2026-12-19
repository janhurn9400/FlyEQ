import RaceKit
import SwiftUI

/// Preview of a received preset in the same look as the share panel. Nothing is stored or sent before the
/// user confirms.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    let preset: SharedPreset
    /// What an EQ text import left out or changed.
    var note: String? = nil
    var onDone: () -> Void
    /// The list is full: pick an EQ to delete, then the preset is added (and played, if `listenAfter`).
    @State private var makeRoom = false
    @State private var listenAfter = false

    var body: some View {
        content
            .makeRoom($makeRoom) { add(listen: listenAfter) }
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

    /// Add, or Listen (live only: asked about the buds when its editor closes or later). With the list full, asks
    /// first which EQ makes room.
    private func add(listen: Bool) {
        guard model.hasProfile else { return }
        guard model.canAddEQ else {
            listenAfter = listen
            makeRoom = true
            return
        }
        if let id = model.importPreset(preset), listen { model.applyCustom(id) }
        onDone()
    }

    /// Where it was made and what that means here: the curve adds to a factory tuning, so it sounds as intended only on
    /// the same tuning.
    private var originNote: String? {
        let device = preset.origin?.device
        switch preset.tuningMatch(stock: model.stockCurves) {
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
                          systemImage: "earbuds")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !preset.matchesChip {
                    Label("Made for \(preset.chip). It may sound different on your earbuds.", systemImage: "exclamationmark.triangle")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                } else if let note {
                    Label(note, systemImage: "text.badge.checkmark")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let note = originNote {
                    Label(note, systemImage: "earbuds")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 6)

            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button(role: .cancel) { onDone() } label: {
                        Text("Cancel").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    Button {
                        add(listen: false)
                    } label: {
                        Text("Add").frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .disabled(!model.hasProfile)
                    Button {
                        add(listen: true)
                    } label: {
                        Label("Listen", systemImage: "play.fill")
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                    .disabled(!model.canWrite)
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
