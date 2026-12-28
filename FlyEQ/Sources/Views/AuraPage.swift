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
    /// The system's light or dark mode (read outside the override below).
    @Environment(\.colorScheme) private var scheme

    /// Set by `auraBackdrop()`: one aura already lies behind several columns, so each column stays clear.
    @Environment(\.auraBackdropShown) private var backdropShown

    func body(content: Content) -> some View {
        if style == .aura {
            content
                .scrollContentBackground(.hidden)
                .containerBackground(for: .navigation) {
                    if backdropShown {
                        Color.clear
                    } else {
                        AppAuraBackground(theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom), glow: glow)
                            .environment(\.colorScheme, scheme)
                    }
                }
                // Dark: a lighter accent, the default blue disappears on the blue and violet blobs.
                .tint(scheme == .dark ? Color(red: 0.56, green: 0.76, blue: 1.0) : AppColor.accent)
                .environment(\.auraActive, true)
                .environment(\.colorScheme, scheme)
                .toolbarColorScheme(scheme, for: .navigationBar)
        } else {
            content
        }
    }
}

/// Full-screen aura for app pages: large blobs on a dark or light base, with a veil for legible text (dark mode:
/// darkening, light mode: a milky white like frosted glass). Brighter than the sheet background
/// (`GlassAuraBackground`), whose glass tint would swallow most of the colour here.
struct AppAuraBackground: View {
    let theme: PresetTheme
    var glow = AppStyle.defaultGlow
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            AuraBlobs(theme: theme)
            if scheme == .dark {
                Color.black.opacity(0.45 - 0.45 * glow)
            } else {
                Color.white.opacity(0.62 - 0.4 * glow)
            }
        }
        .ignoresSafeArea()
    }
}

/// Rows of a list section: translucent in the Aura look, default otherwise.
struct AuraRows: ViewModifier {
    @Environment(\.auraActive) private var aura
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        // Low glow: nearly solid panes. High glow: a faint pane, the aura shines through.
        content.listRowBackground(aura ? Self.pane(glow, scheme) : nil)
    }

    @ViewBuilder static func pane(_ glow: Double, _ scheme: ColorScheme) -> some View {
        if scheme == .dark {
            ZStack {
                Color.black.opacity(0.6 * (1 - glow))
                Color.white.opacity(0.06 + 0.04 * glow)
            }
        } else {
            // Frosted glass: milky white, more see-through with more glow.
            Color.white.opacity(0.78 - 0.4 * glow)
        }
    }
}

/// A row whose content animates by itself (`.animation(_:value:)`, changing text or numbers). iOS applies such an
/// animation only in rows with a background of their own: with the list's built-in one the text switched hard, while
/// the Aura look (own panes) animated. Same colour as the built-in one, but it covers the highlight of a pressed row,
/// so not for rows that are links or buttons.
struct LiveRow: ViewModifier {
    @Environment(\.auraActive) private var aura
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.listRowBackground(row)
    }

    @ViewBuilder private var row: some View {
        if aura { AuraRows.pane(glow, scheme) } else { Color(.secondarySystemGroupedBackground) }
    }
}

/// One aura behind side-by-side columns (wide layout), so the blobs run across the whole screen.
struct AuraBackdrop: ViewModifier {
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow

    func body(content: Content) -> some View {
        if style == .aura {
            content
                .environment(\.auraBackdropShown, true)
                .background { AppAuraBackground(theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom), glow: glow) }
        } else {
            content
        }
    }
}

/// Keeps list rows at a readable width on wide screens: the side margins grow, the background still fills.
struct ReadableWidth: ViewModifier {
    var maxWidth: CGFloat
    /// The side inset of an inset-grouped list on a phone-sized column.
    static let listInset: CGFloat = 20
    @State private var margin: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // nil keeps the list's own insets (rounded inset-grouped rows) while the screen is narrow enough, also
            // just above `maxWidth`, where the centring margin would be thinner than those insets.
            .contentMargins(.horizontal, margin > Self.listInset ? margin : nil, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                margin = max(0, (width - maxWidth) / 2)
            }
    }
}

extension EnvironmentValues {
    @Entry var auraActive = false
    @Entry var auraBackdropShown = false
}

extension View {
    /// One aura behind several columns; the pages inside keep a clear navigation background.
    func auraBackdrop() -> some View { modifier(AuraBackdrop()) }

    /// Lists and forms no wider than `maxWidth` (centered) on wide screens.
    func readableWidth(_ maxWidth: CGFloat = 680) -> some View { modifier(ReadableWidth(maxWidth: maxWidth)) }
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

extension View {
    /// For a list row whose text or numbers change in place, else iOS drops the animation (`LiveRow`). Nothing on the Mac.
    @ViewBuilder func liveRow() -> some View {
        #if os(iOS)
        modifier(LiveRow())
        #else
        self
        #endif
    }
}

/// Background of the app's own full sheets (hearing test, Find my sound, function test): the same as the pages
/// behind them, so glass on them (the tone drop, glass buttons) has the same colours to bend as in the editor.
/// iPhone: the aura in the Aura look, the grouped background otherwise. Mac: the window's plain colour.
struct SheetPageBackground: View {
    @Environment(\.colorScheme) private var scheme
    #if os(iOS)
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow
    #endif

    var body: some View {
        #if os(iOS)
        if style == .aura {
            AppAuraBackground(theme: AppStyle.auraTheme(index: auraIndex, custom: auraCustom), glow: glow)
        } else {
            Color(.systemGroupedBackground).ignoresSafeArea()
        }
        #else
        scheme == .dark ? Color(red: 0.09, green: 0.09, blue: 0.12) : Color(red: 0.96, green: 0.96, blue: 0.98)
        #endif
    }
}
