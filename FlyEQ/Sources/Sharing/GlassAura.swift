import SwiftUI

/// Sheet background on iPhone, like the Mac popup: dark glass with the colour blobs glowing through as an aura.
struct GlassAuraBackground: View {
    let theme: PresetTheme
    var intensity = 1.0

    var body: some View {
        ZStack {
            AuraBlobs(theme: theme, showsBase: false, intensity: intensity)
            Color.clear.glassEffect(.clear.tint(.black.opacity(0.62)), in: .rect)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}
