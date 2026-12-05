#if os(macOS)
import RaceKit
import SwiftUI

/// The share popup in the menu bar panel: its own Liquid Glass bubble with an arrow at the share button it grows
/// out of, drawn in the same window as the menu. A separate window would take the focus, and the menu's glass
/// would then switch to its inactive look (no longer see-through).
struct ShareBubble: View {
    @Environment(AppModel.self) private var model
    let share: MenuPanelState.Share
    let isOpen: Bool

    static let size = CGSize(width: 400, height: 600)

    var body: some View {
        let size = Self.size
        let arrow = MenuPanelState.arrowHeight
        let shape = BubbleShape(arrowX: share.arrowX, cornerRadius: 28, arrowAtBottom: share.arrowAtBottom)
        let theme = model.customEQ(share.id).map { PresetTheme.at($0.effectiveTheme) } ?? PresetTheme.at(0)

        ShareView(id: share.id)
            .padding(.top, share.arrowAtBottom ? 0 : arrow)
            .padding(.bottom, share.arrowAtBottom ? arrow : 0)
            .frame(width: size.width, height: size.height + arrow)
            .clipShape(shape)
            // Clear glass, darkened: what is behind (the menu, the desktop) shows faintly through, the aura behind
            // it glows and is bent at the curved edges by the glass itself.
            // Plain themes: the card's own light or dark background, nearly opaque.
            .glassEffect(.clear.tint(theme.plain.map { AuraBlobs.base($0).opacity(0.9) } ?? .black.opacity(0.62)), in: shape)
            .background {
                AuraBlobs(theme: theme, showsBase: false)
                    .clipShape(shape)
                    .animation(.smooth, value: theme.name)
            }
            .scaleEffect(isOpen ? 1 : 0.8,
                         anchor: UnitPoint(x: share.arrowX / size.width, y: share.arrowAtBottom ? 1 : 0))
            .opacity(isOpen ? 1 : 0)
            .environment(\.colorScheme, theme.plain ?? .dark)
    }
}
#endif
