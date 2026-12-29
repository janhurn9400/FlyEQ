import SwiftUI

/// Once per pair of Max V3 TB: the headphones hold loud bass back, and FlyEQ has something against it. It only leads to
/// Experimental Settings and says what is there; the warning before the bass fix still comes.
struct BassFixSuggestion: View {
    @Environment(AppModel.self) private var model
    var onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "flask.fill")
                    .font(.title3)
                    .foregroundStyle(AppColor.warn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Music gets quieter with loud bass?")
                        .font(.app(.subheadline, weight: .demiBold))
                    Text("The Max V3 TB holds back loud bass and pulls the whole song down with it. FlyEQ has a fix for that. It is experimental and riskier than other settings, because it changes the headphones themselves.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { model.closeBassFixSuggestion() } label: { Text("Not Now").frame(maxWidth: .infinity) }
                    .glassButton()
                Button {
                    model.closeBassFixSuggestion()
                    onOpen()
                } label: { Text("Show Settings").frame(maxWidth: .infinity) }
                    .glassButton()
            }
            .lineLimit(1)
        }
    }
}
