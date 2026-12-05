import SwiftUI

/// Sheet background on iPhone, like the Mac popup: glass with the colour blobs glowing through as an aura
/// (dark glass in dark mode, bright frosted glass in light mode).
struct GlassAuraBackground: View {
    let theme: PresetTheme
    var intensity = 1.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let plain = theme.plain {
            // Plain card theme: the sheet shows the card's light or dark background, like the exported image.
            AuraBlobs.base(plain).ignoresSafeArea()
        } else {
            ZStack {
                AuraBlobs(theme: theme, showsBase: false, intensity: intensity)
                Color.clear.glassEffect(.clear.tint(scheme == .dark ? .black.opacity(0.62) : .white.opacity(0.5)), in: .rect)
            }
            .ignoresSafeArea()
        }
    }
}
