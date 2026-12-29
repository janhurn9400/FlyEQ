import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The text input behind the big wish: the system's text view with invisible letters, which brings the keyboard, the
/// caret and the selection. The letters in front are drawn by `LyricComposer`, because each one eases in.
///
/// Not a SwiftUI `TextField`: `Text` and `TextField` break lines differently (`Text` moves a word down rather than
/// leave a short last line), so from the second line on the caret stood in the middle of the text. This one reports
/// where it breaks its lines, and the letters in front follow it.
struct WishField {
    @Binding var text: String
    /// The text with a line break wherever the field wraps.
    @Binding var wrapped: String
    @Binding var focused: Bool
    static let lineSpacing: CGFloat = 6

    /// `string` with "\n" added at every wrap.
    static func wrap(_ string: String, layout: NSLayoutManager) -> String {
        let ns = string as NSString
        var out = "", glyph = 0
        while glyph < layout.numberOfGlyphs {
            var line = NSRange()
            layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
            guard line.length > 0 else { break }
            let part = ns.substring(with: layout.characterRange(forGlyphRange: line, actualGlyphRange: nil))
            out += part
            glyph = NSMaxRange(line)
            if glyph < layout.numberOfGlyphs, !part.hasSuffix("\n") { out += "\n" }
        }
        return out
    }

    private static var paragraph: NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = lineSpacing
        return p
    }

    @MainActor final class Coordinator: NSObject {
        var parent: WishField
        init(_ parent: WishField) { self.parent = parent }

        func changed(_ text: String, _ layout: NSLayoutManager?) {
            parent.text = text
            wrap(text, layout)
        }

        func wrap(_ text: String, _ layout: NSLayoutManager?) {
            guard let layout, let box = layout.textContainers.first else { return }
            // Room for every line, also a new one the field has not grown for yet (UIKit sets it back with each layout).
            box.size.height = .greatestFiniteMagnitude
            layout.ensureLayout(for: box)
            let new = WishField.wrap(text, layout: layout)
            if new != parent.wrapped { parent.wrapped = new }
        }
    }

    @MainActor func makeCoordinator() -> Coordinator { Coordinator(self) }
}

#if os(iOS)
extension WishField: UIViewRepresentable {
    final class Field: UITextView {
        var wantsFocus = false
        var onResize: () -> Void = {}
        private var known = CGSize.zero

        /// SwiftUI asks for the focus before the view is in its window.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if wantsFocus, window != nil { becomeFirstResponder() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != known else { return }
            known = bounds.size
            Task { @MainActor [weak self] in self?.onResize() }
        }

        /// Keeps the line being typed above the keyboard.
        func showCaret() {
            guard let caret = selectedTextRange.map({ caretRect(for: $0.end) }), !caret.isInfinite, !caret.isNull else { return }
            var view = superview
            while let v = view, !(v is UIScrollView) { view = v.superview }
            guard let scroll = view as? UIScrollView else { return }
            scroll.scrollRectToVisible(convert(caret.insetBy(dx: 0, dy: -12), to: scroll), animated: true)
        }
    }

    private static var font: UIFont {
        let base = UIFont(name: Font.AppWeight.bold.postScriptName, size: Font.TextStyle.largeTitle.baseSize)
            ?? .boldSystemFont(ofSize: Font.TextStyle.largeTitle.baseSize)
        return UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base)
    }

    func makeUIView(context: Context) -> Field {
        let field = Field(usingTextLayoutManager: false)
        field.isScrollEnabled = false
        field.backgroundColor = .clear
        field.textContainerInset = .zero
        field.textContainer.lineFragmentPadding = 0
        field.typingAttributes = Self.attributes
        field.accessibilityLabel = String(localized: "Your wish")
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.onResize = { [weak field, coordinator = context.coordinator] in
            guard let field else { return }
            coordinator.wrap(field.text, field.layoutManager)
        }
        return field
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: UIColor.clear, .paragraphStyle: paragraph]
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.text != text {
            field.attributedText = NSAttributedString(string: text, attributes: Self.attributes)
            field.typingAttributes = Self.attributes
            let coordinator = context.coordinator
            Task { @MainActor in coordinator.wrap(field.text, field.layoutManager) }
        }
        guard field.wantsFocus != focused else { return }
        field.wantsFocus = focused
        guard field.window != nil else { return }
        // After this update: changing the responder reports back into the state.
        Task { @MainActor in
            if field.wantsFocus { field.becomeFirstResponder() } else { field.resignFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

extension WishField.Coordinator: UITextViewDelegate {
    func textViewDidChange(_ view: UITextView) {
        changed(view.text, view.layoutManager)
        // Once the field has grown to the new line.
        Task { @MainActor in (view as? WishField.Field)?.showCaret() }
    }

    func textViewDidBeginEditing(_ view: UITextView) { report(view, true) }
    func textViewDidEndEditing(_ view: UITextView) { report(view, false) }

    private func report(_ view: UITextView, _ on: Bool) {
        (view as? WishField.Field)?.wantsFocus = on
        if parent.focused != on { parent.focused = on }
    }
}
#else
extension WishField: NSViewRepresentable {
    final class Field: NSTextView {
        var wantsFocus = false
        var onResize: () -> Void = {}
        var onFocus: (Bool) -> Void = { _ in }

        /// SwiftUI asks for the focus before the view is in its window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if wantsFocus { window?.makeFirstResponder(self) }
        }

        override func setFrameSize(_ size: NSSize) {
            let changed = size.width != frame.width
            super.setFrameSize(size)
            if changed { Task { @MainActor [weak self] in self?.onResize() } }
        }

        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok { onFocus(true) }
            return ok
        }

        override func resignFirstResponder() -> Bool {
            let ok = super.resignFirstResponder()
            if ok { onFocus(false) }
            return ok
        }
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        let size = Font.TextStyle.largeTitle.baseSize
        return [.font: NSFont(name: Font.AppWeight.bold.postScriptName, size: size) ?? .boldSystemFont(ofSize: size),
                .foregroundColor: NSColor.clear, .paragraphStyle: paragraph]
    }

    func makeNSView(context: Context) -> Field {
        // TextKit 1, whose layout manager tells where the lines break.
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let box = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(box)
        let field = Field(frame: .zero, textContainer: box)
        field.drawsBackground = false
        field.isRichText = false
        field.allowsUndo = true
        field.textContainerInset = .zero
        box.lineFragmentPadding = 0
        box.widthTracksTextView = true
        field.typingAttributes = Self.attributes
        field.insertionPointColor = .controlAccentColor
        field.setAccessibilityLabel(String(localized: "Your wish"))
        field.delegate = context.coordinator
        let coordinator = context.coordinator
        field.onResize = { [weak field] in
            guard let field else { return }
            coordinator.wrap(field.string, field.layoutManager)
        }
        field.onFocus = { [weak field] on in
            field?.wantsFocus = on
            Task { @MainActor in if coordinator.parent.focused != on { coordinator.parent.focused = on } }
        }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.string != text {
            field.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes))
            field.typingAttributes = Self.attributes
            let coordinator = context.coordinator
            Task { @MainActor in coordinator.wrap(field.string, field.layoutManager) }
        }
        guard field.wantsFocus != focused else { return }
        field.wantsFocus = focused
        guard let window = field.window else { return }
        Task { @MainActor in
            if field.wantsFocus { window.makeFirstResponder(field) }
            else if window.firstResponder === field { window.makeFirstResponder(nil) }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let layout = nsView.layoutManager, let box = nsView.textContainer else { return nil }
        if box.size.width != width { box.size.width = width }
        layout.ensureLayout(for: box)
        let line = layout.defaultLineHeight(for: Self.attributes[.font] as! NSFont)
        let height = max(layout.usedRect(for: box).height, layout.extraLineFragmentRect.maxY, line)
        return CGSize(width: width, height: ceil(height))
    }
}

extension WishField.Coordinator: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextView else { return }
        changed(field.string, field.layoutManager)
        Task { @MainActor in field.scrollRangeToVisible(field.selectedRange()) }
    }
}
#endif
