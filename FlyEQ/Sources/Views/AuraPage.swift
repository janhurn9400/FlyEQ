import SwiftUI

#if os(iOS)

/// iPhone Aura look for a whole page (home, editor, settings, log): the colour blobs fill the screen behind the
/// navigation container, lists drop their opaque background and rows turn into translucent panes, so the aura
/// glows through the content instead of only showing at the edges.
struct AuraPage: ViewModifier {
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow

    func body(content: Content) -> some View {
        if style == .aura {
            content
                .scrollContentBackground(.hidden)
                .containerBackground(for: .navigation) {
                    AppAuraBackground(theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom), glow: glow)
                }
                // Lighter accent: the default blue disappears on the blue and violet blobs.
                .tint(Color(red: 0.56, green: 0.76, blue: 1.0))
                .environment(\.auraActive, true)
                .environment(\.colorScheme, .dark)
                .toolbarColorScheme(.dark, for: .navigationBar)
        } else {
            content
        }
    }
}

/// Full-screen aura for app pages: dark base, large blobs, a light veil for legible text. Brighter than the
/// sheet background (`GlassAuraBackground`), whose glass tint would swallow most of the colour here.
struct AppAuraBackground: View {
    let theme: PresetTheme
    var glow = AppStyle.defaultGlow

    var body: some View {
        ZStack {
            AuraBlobs(theme: theme)
            Color.black.opacity(0.45 - 0.45 * glow)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// Rows of a list section: translucent in the Aura look, default otherwise.
struct AuraRows: ViewModifier {
    @Environment(\.auraActive) private var aura
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow

    func body(content: Content) -> some View {
        // Low glow: darker, nearly solid panes. High glow: a faint light pane, the aura shines through.
        content.listRowBackground(aura ? Self.pane(glow) : nil)
    }

    static func pane(_ glow: Double) -> some View {
        ZStack {
            Color.black.opacity(0.6 * (1 - glow))
            Color.white.opacity(0.06 + 0.04 * glow)
        }
    }
}

extension EnvironmentValues {
    @Entry var auraActive = false
}

#endif

extension View {
    /// iPhone Aura look for a page; no effect on the Mac (the menu panel draws its own aura).
    @ViewBuilder func auraPage() -> some View {
        #if os(iOS)
        modifier(AuraPage())
        #else
        self
        #endif
    }

    /// Translucent rows for a list section in the iPhone Aura look; no effect on the Mac.
    @ViewBuilder func auraRows() -> some View {
        #if os(iOS)
        modifier(AuraRows())
        #else
        self
        #endif
    }
}
