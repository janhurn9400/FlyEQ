import SwiftUI

// iOS 18 fallback. The app is built for Liquid Glass (iOS 26 / macOS 26); on iOS 18 the same views use materials and
// the standard bordered buttons instead. Everything that needs iOS 26 goes through these helpers, so the views
// themselves stay free of availability checks. The Mac app requires macOS 26, so there these are always the glass.

/// A Liquid Glass description that can be written on iOS 18 too (`Glass` itself exists only from iOS 26).
struct AppGlass {
    var clear = false
    var tint: Color?
    var interactive = false

    static let regular = AppGlass()
    static let clear = AppGlass(clear: true)

    func tint(_ color: Color?) -> AppGlass { var g = self; g.tint = color; return g }
    func interactive(_ on: Bool = true) -> AppGlass { var g = self; g.interactive = on; return g }

    @available(iOS 26, macOS 26, *)
    var glass: Glass {
        var g: Glass = clear ? .clear : .regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

extension View {
    /// `glassEffect` on iOS 26; a material with the same shape (and tint) on iOS 18.
    @ViewBuilder
    func appGlass(_ glass: AppGlass = .regular, in shape: some Shape) -> some View {
        if #available(iOS 26, macOS 26, *) {
            glassEffect(glass.glass, in: shape)
        } else {
            background {
                ZStack {
                    shape.fill(glass.clear ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                    if let tint = glass.tint { shape.fill(tint) }
                    shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
            }
        }
    }

    /// The list's swipe actions for a row outside a `List` (from iOS 27 / macOS 27; nothing before, so the same action
    /// also needs a place in a menu). The scroll view around it gets `rowSwipeContainer()`.
    @ViewBuilder
    func rowSwipeActions(@ViewBuilder _ actions: () -> some View) -> some View {
        if #available(iOS 27, macOS 27, *) { swipeActions(edge: .trailing, content: actions) } else { self }
    }

    /// Only one row open at a time, closed by scrolling or a tap elsewhere, as in a `List`.
    @ViewBuilder
    func rowSwipeContainer() -> some View {
        if #available(iOS 27, macOS 27, *) { swipeActionsContainer() } else { self }
    }

    /// `glassEffect()` with its default capsule.
    func appGlass(_ glass: AppGlass = .regular) -> some View { appGlass(glass, in: .capsule) }

    /// `glassEffectID` on iOS 26 (glass shapes morph into each other); nothing on iOS 18.
    @ViewBuilder
    func appGlassID(_ id: some Hashable & Sendable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, macOS 26, *) { glassEffectID(id, in: namespace) } else { self }
    }

    /// The page's main action: prominent glass on iOS 26, bordered prominent on iOS 18.
    @ViewBuilder
    func prominentButton() -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent).modifier(WhiteLabelWhenEnabled())
        }
    }

    /// A secondary button: glass on iOS 26, bordered on iOS 18. Text in the primary colour (white or black) instead of
    /// the blue tint, which is hard to read on the aura's blue and violet.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glass).foregroundStyle(.primary)
        } else {
            buttonStyle(.bordered).foregroundStyle(.primary)
        }
    }

    /// A glass button in clear glass with `tint`; bordered with that tint on iOS 18.
    @ViewBuilder
    func clearGlassButton(tint: Color) -> some View {
        if #available(iOS 26, macOS 26, *) {
            buttonStyle(.glass(.clear.tint(tint)))
        } else {
            buttonStyle(.bordered).tint(tint)
        }
    }

    /// `buttonSizing(.flexible)` where it exists.
    @ViewBuilder
    func flexibleButtonSizing() -> some View {
        if #available(iOS 26, macOS 26, *) { buttonSizing(.flexible) } else { self }
    }

    #if os(iOS)
    /// The tab bar shrinks while scrolling down (iOS 26).
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
    #endif
}

/// Inside a list row iOS 18 tints a prominent button's icon with the accent, blue on blue: a white label instead.
/// Disabled, the system's grey label stays, white would vanish on the grey button.
private struct WhiteLabelWhenEnabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if isEnabled { content.foregroundStyle(.white) } else { content }
    }
}

/// `GlassEffectContainer` on iOS 26 (neighbouring glass blends and morphs); the plain content on iOS 18.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// The system close button (`role: .close`, iOS 26); an "xmark" button with the same label on iOS 18.
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            Button(role: .close, action: action)
        } else {
            Button("Close", systemImage: "xmark", action: action)
                .labelStyle(.iconOnly)
        }
    }
}

/// A dB slider that fills from 0 (`neutralValue`) with tick marks (iOS 26; iOS snaps to them, so one tick per dB gives
/// whole-dB steps). On iOS 18: a plain slider with a neutral fill, in 1 dB steps when `ticks` are given.
struct DBSlider<Label: View>: View {
    let value: Binding<Double>
    let range: ClosedRange<Double>
    var ticks: [Double] = []
    var onDrag: (Bool) -> Void = { _ in }
    @ViewBuilder var label: Label

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            if ticks.isEmpty {
                Slider(value: value, in: range, neutralValue: 0, label: { label }, onEditingChanged: onDrag)
            } else {
                Slider(value: value, in: range, neutralValue: 0) { label } ticks: {
                    SliderTickContentForEach(ticks, id: \.self) { SliderTick($0) }
                }
            }
        } else {
            // iOS 18 fills from the minimum, so 0 dB would look like a half boost: the fill takes the track's own
            // colour (systemFill, the same in light and dark), so the track reads as one even line.
            Group {
                // Steps only while every tick is a whole dB: a typed 3.5 dB would jump to 4 on touch.
                if ticks.isEmpty || ticks.contains(where: { $0 != $0.rounded() }) {
                    Slider(value: value, in: range, onEditingChanged: onDrag) { label }
                } else {
                    Slider(value: value, in: range, step: 1) { label }
                }
            }
            .tint(Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255, opacity: 0.36))
        }
    }
}

// MARK: - Haptics

extension View {
    /// Haptics for a value the user drags. iPhone: a tick for every step, a firmer one at a `mark` (0 dB, a named level).
    /// Mac: the trackpad's alignment click at a mark only, and only while the button is held, since a click on a button
    /// is felt already. The Mac plays nothing but `.alignment` and `.levelChange`; `.selection` stays silent there.
    /// `ticks` false: only the marks, for values without steps.
    func dragFeedback<V: Equatable>(_ value: V, ticks: Bool = true, mark: @escaping (_ old: V, _ new: V) -> Bool) -> some View {
        sensoryFeedback(trigger: value) { old, new in
            #if os(macOS)
            mark(old, new) && NSEvent.pressedMouseButtons != 0 ? .alignment : nil
            #else
            mark(old, new) ? .impact(weight: .medium) : ticks ? .selection : nil
            #endif
        }
    }
}

/// A gain that reaches 0 dB or passes it.
func reachesZero(_ old: Double, _ new: Double) -> Bool { old != 0 && (new == 0 || (old < 0) != (new < 0)) }
