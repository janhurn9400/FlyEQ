import RaceKit
import SwiftUI

/// BES2600 earbuds hold an EQ that is neither their saved one nor from this device: say so, and let the user keep it.
struct BESForeignEQNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isReady, model.session.besEQ == .otherEQ {
            VStack(alignment: .leading, spacing: 8) {
                Text("The earbuds play an EQ from another app or device. Pick “Original EQ” or one of yours to replace it, or let FlyEQ use it as the original from now on.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use as Original EQ") { model.adoptBESEQ() }
                    .font(.app(.footnote, weight: .demiBold))
                    .buttonStyle(.borderless)
                    .disabled(!model.canPickEQ)
            }
            .padding(.vertical, 4)
        }
    }
}

/// BES2600: an EQ never plays louder than the earbuds' own one, so a strong one is only taken in part.
struct BESShareNote: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        if model.isReady, model.session.isBES, model.eqChoice == .custom(id), model.session.customEQShare < 0.99 {
            Label("Plays at \(model.session.customEQShare.formatted(.percent.precision(.fractionLength(0)))): more would be louder than the original EQ allows.",
                  systemImage: "speaker.wave.1")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
