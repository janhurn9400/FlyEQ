import SwiftUI

extension View {
    /// Closing a sheet or window with work in progress, like Mail's draft sheet.
    /// iPhone: a swipe down. Mac: the window's close button or ⌘W.
    /// - `allowed`: it closes as usual, then `onDismiss` runs.
    /// - otherwise it stays (the sheet springs back) and `onAttempt` runs, to ask what should happen.
    /// Closing from the app's own buttons runs neither.
    func sheetDismissal(allowed: Bool, onAttempt: @escaping () -> Void, onDismiss: @escaping () -> Void = {}) -> some View {
        #if os(iOS)
        interactiveDismissDisabled(!allowed)
            .background(DismissalProbe(onAttempt: onAttempt, onDismiss: onDismiss).frame(width: 0, height: 0))
        #else
        background(WindowCloseProbe(allowed: allowed, onAttempt: onAttempt, onDismiss: onDismiss).frame(width: 0, height: 0))
        #endif
    }
}

#if os(iOS)
/// Puts itself between the sheet's presentation controller and SwiftUI's own delegate: it hears the swipe attempts
/// and swipe dismissals and passes every call on unchanged.
private struct DismissalProbe: UIViewControllerRepresentable {
    var onAttempt: () -> Void
    var onDismiss: () -> Void

    func makeUIViewController(context: Context) -> Probe { Probe() }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.proxy.onAttempt = onAttempt
        probe.proxy.onDismiss = onDismiss
        probe.install()
    }

    final class Probe: UIViewController {
        let proxy = Proxy()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        /// SwiftUI may set its delegate again, so this runs on every update.
        func install() {
            var root: UIViewController = self
            while let parent = root.parent { root = parent }
            guard root.presentingViewController != nil, let controller = root.presentationController else { return }
            if controller.delegate !== proxy {
                proxy.original = controller.delegate
                controller.delegate = proxy
            }
        }
    }

    final class Proxy: NSObject, UIAdaptivePresentationControllerDelegate {
        weak var original: UIAdaptivePresentationControllerDelegate?
        var onAttempt: () -> Void = {}
        var onDismiss: () -> Void = {}

        func presentationControllerDidAttemptToDismiss(_ controller: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(controller)
            onAttempt()
        }

        func presentationControllerDidDismiss(_ controller: UIPresentationController) {
            original?.presentationControllerDidDismiss?(controller)
            onDismiss()
        }

        // Everything else goes to SwiftUI's delegate as before.
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : nil
        }
    }
}
#endif

#if os(macOS)
/// Becomes its window's delegate: a close by the user (close button, ⌘W) asks `allowed` first and runs
/// `onDismiss` once the window is gone; closes from code (`close()`) pass straight through.
private struct WindowCloseProbe: NSViewRepresentable {
    var allowed: Bool
    var onAttempt: () -> Void
    var onDismiss: () -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.allowed = allowed
        probe.onAttempt = onAttempt
        probe.onDismiss = onDismiss
        probe.install()
    }

    final class Probe: NSView, NSWindowDelegate {
        var allowed = true
        var onAttempt: () -> Void = {}
        var onDismiss: () -> Void = {}
        private var closingByUser = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
        }

        func install() {
            if let window, window.delegate !== self { window.delegate = self }
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard allowed else {
                onAttempt()
                return false
            }
            closingByUser = true
            return true
        }

        func windowWillClose(_ notification: Notification) {
            if closingByUser { onDismiss() }
            closingByUser = false
        }
    }
}
#endif
