import SwiftUI

/// Zoom transitions (iOS): a sheet or pushed page grows out of the button or row that opened it and shrinks back
/// into it when closed or swiped away. One namespace for the whole app (set by `HomeView`), so a sheet presented
/// from the root view can still grow out of a button deep in a list. When the source is not on screen, or with
/// Reduce Motion, iOS falls back to the normal presentation by itself. No-ops on the Mac.
#if os(iOS)
private struct ZoomSpaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var zoomSpace: Namespace.ID? {
        get { self[ZoomSpaceKey.self] }
        set { self[ZoomSpaceKey.self] = newValue }
    }
}

private struct ZoomSource: ViewModifier {
    let id: String
    @Environment(\.zoomSpace) private var space

    func body(content: Content) -> some View {
        if let space { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}

private struct ZoomDestination: ViewModifier {
    let id: String?
    @Environment(\.zoomSpace) private var space

    func body(content: Content) -> some View {
        if let space, let id { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}
#endif

extension View {
    /// Marks the view a sheet or page with the same `id` grows out of.
    func zoomSource(_ id: String) -> some View {
        #if os(iOS)
        modifier(ZoomSource(id: id))
        #else
        self
        #endif
    }

    /// On the presented sheet or page: grow out of the `zoomSource` with this id (nil: normal presentation).
    func zoomed(from id: String?) -> some View {
        #if os(iOS)
        modifier(ZoomDestination(id: id))
        #else
        self
        #endif
    }
}
