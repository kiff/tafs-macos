import AppKit
import SwiftUI

/// The chat box's text, as the iPad's grows: it wraps onto the next line and grows to `maxLines`, then scrolls, where a
/// one-line `TextField` ran its words off the edge (macOS 12 has no vertical `TextField`). Return
/// sends; Shift-Return or Option-Return starts a new line. The words stay in `text`, so dictation, Retry and the draft
/// kept across Coach and the taf's chat read and write them as before.
struct ComposerText: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var fontSize: CGFloat = 16
    var maxLines: Int = 6
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let view = PlaceholderTextView()
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: fontSize)
        view.textColor = .labelColor
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.placeholder = placeholder
        view.string = text
        view.setAccessibilityLabel(placeholder)
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? PlaceholderTextView else { return }
        if view.string != text { view.string = text }
        if view.placeholder != placeholder { view.placeholder = placeholder; view.setAccessibilityLabel(placeholder); view.needsDisplay = true }
        view.font = .systemFont(ofSize: fontSize)
    }

    /// The box's height for its words: one line at least, `maxLines` at most, then it scrolls.
    static func height(of text: String, width: CGFloat, fontSize: CGFloat, maxLines: Int) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize)
        let line = ceil(font.ascender - font.descender + font.leading)
        guard width > 0 else { return line }
        // A trailing empty line counts too: after Shift-Return at the end, the box grows before anything is typed.
        let measured = text.isEmpty ? " " : (text.hasSuffix("\n") ? text + " " : text)
        let used = (measured as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).height
        return min(max(ceil(used), line), line * CGFloat(maxLines))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerText
        init(_ parent: ComposerText) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            // Shift or Option with Return: a new line. Return alone: send, as the one-line box did.
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            if flags.contains(.shift) || flags.contains(.option) {
                textView.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            parent.onSubmit()
            return true
        }
    }
}

/// An `NSTextView` that draws its placeholder while empty, as a `TextField`'s.
final class PlaceholderTextView: NSTextView {
    var placeholder = ""
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? .systemFont(ofSize: 16), .foregroundColor: NSColor.placeholderTextColor]
        (placeholder as NSString).draw(at: NSPoint(x: textContainerInset.width, y: textContainerInset.height), withAttributes: attrs)
    }
    override func didChangeText() { super.didChangeText(); needsDisplay = true }
}
