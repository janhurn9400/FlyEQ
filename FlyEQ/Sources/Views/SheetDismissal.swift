import SwiftUI

extension View {
    /// Swipe-to-close for a sheet with work in progress, like Mail's draft sheet.
    /// - `allowed`: the sheet closes on a swipe as usual, then `onDismiss` runs.
    /// - otherwise the sheet springs back and `onAttempt` runs, to ask what should happen.
    /// macOS windows have no swipe, so there this only blocks nothing.
    func sheetDismissal(allowed: Bool, onAttempt: @escaping () -> Void, onDismiss: @escaping () -> Void = {}) -> some View {
        #if os(iOS)
        interactiveDismissDisabled(!allowed)
            .background(DismissalProbe(onAttempt: onAttempt, onDismiss: onDismiss).frame(width: 0, height: 0))
        #else
        self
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
