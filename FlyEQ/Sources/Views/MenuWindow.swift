#if os(macOS)
import RaceKit
import SwiftUI

/// The menu pulled out into a normal window (`MenuBarController.detach`): the same menu and pages, with standard window
/// controls, so macOS moves, resizes and tiles it. Wide enough, the menu stays beside the page; narrow, the page
/// takes its place as in the bubble.
struct MenuWindowRoot: View {
    let state: MenuPanelState
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var auraGlow = AppStyle.defaultGlow
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var model

    /// From this width on, menu and page fit side by side.
    private static let sideBySide: CGFloat = 800

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= Self.sideBySide
            let page = state.subPage
            HStack(spacing: 0) {
                if wide || page == nil {
                    ScrollView {
                        MenuBarView(inWindow: true) { id in
                            withAnimation(MenuPanelState.morph) { state.editing = id }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    // The editor names the window after its EQ.
                    .navigationTitle("FlyEQ")
                    .frame(width: page == nil ? nil : MenuPanelState.menuWidth)
                    .transition(.opacity)
                }
                if let page {
                    MenuSubPage(page: page, state: state, inWindow: true)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .id(state.page)
                        .transition(.opacity)
                }
            }
            .animation(MenuPanelState.morph, value: wide)
        }
        .modelStage()
        .background { background.ignoresSafeArea() }
        .overlay { sharePopover.ignoresSafeArea() }
        .environment(\.isOnScreen, state.isOnScreen)
    }

    @ViewBuilder private var background: some View {
        if let theme = state.importing.map({ PresetTheme.at($0.theme) })
            ?? (style == .aura ? AppStyle.auraTheme(index: auraIndex, custom: auraCustom) : nil) {
            ZStack {
                AuraBlobs.base(scheme)
                AuraBlobs(theme: theme, showsBase: false, intensity: AppStyle.menuIntensity(auraGlow))
            }
        } else {
            AppStyle.standardBase(scheme)
        }
    }

    /// The share panel at its button. The overlay covers the whole window, so window coordinates fit.
    private var sharePopover: some View {
        Color.clear
            .allowsHitTesting(false)
            .popover(item: Binding(get: { state.share }, set: { state.share = $0 }),
                     attachmentAnchor: .rect(.rect(state.share?.button ?? .zero)), arrowEdge: .bottom) { share in
                let theme = PresetTheme.at(model.customEQ(share.id)?.effectiveTheme ?? 0)
                ShareView(id: share.id)
                    .frame(width: ShareBubble.size.width, height: ShareBubble.size.height)
                    .background { AuraBlobs(theme: theme).ignoresSafeArea() }
                    .environment(\.colorScheme, theme.plain ?? .dark)
                    .background(PopoverAppearance(scheme: theme.plain ?? .dark))
            }
    }
}

extension MenuPanelState.Share: Identifiable {}

/// Makes the popover's own window dark or light: its vibrant text follows the window, not the SwiftUI environment.
private struct PopoverAppearance: NSViewRepresentable {
    let scheme: ColorScheme

    final class Probe: NSView {
        var look: NSAppearance? { didSet { window?.appearance = look } }
        override func viewDidMoveToWindow() { window?.appearance = look }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.look = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) }
}

/// In the window's title bar: back into the menu bar.
struct AttachButton: View {
    var body: some View {
        Button("Back to the Menu Bar", systemImage: "menubar.arrow.up.rectangle") { MenuBarController.shared?.attach() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Back to the Menu Bar")
            .padding(.horizontal, 10)
            .frame(height: 28)
    }
}
#endif
