import AppKit
import SwiftUI

struct TranslationTextEditor: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let onSubmit: () -> Void
    let onHistory: (Bool) -> Bool
    let onCompositionChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let editor = Editor()
        editor.isRichText = false
        editor.drawsBackground = false
        editor.textColor = .labelColor
        editor.insertionPointColor = .labelColor
        editor.textContainerInset = NSSize(width: 0, height: Theme.Spacing.sm)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = .width
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.delegate = context.coordinator
        editor.onHistory = onHistory
        editor.onCompositionChange = { [weak coordinator = context.coordinator] editor, composing in
            guard let coordinator else { return }
            coordinator.parent.onCompositionChange(composing)
            if !composing { coordinator.parent.text = editor.string }
        }
        editor.setAccessibilityLabel(String(localized: "Source text"))
        editor.apply(fontSize: fontSize)
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? Editor else { return }
        if editor.string != text, !editor.hasMarkedText() { editor.string = text }
        if editor.font?.pointSize != fontSize { editor.apply(fontSize: fontSize) }
        editor.onHistory = onHistory
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranslationTextEditor
        init(_ parent: TranslationTextEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView, !editor.hasMarkedText() else { return }
            parent.text = editor.string
        }
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)), !textView.hasMarkedText() else {
                return false
            }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertText("\n", replacementRange: textView.selectedRange())
            } else {
                parent.onSubmit()
            }
            return true
        }
    }

    final class Editor: NSTextView {
        var onHistory: ((Bool) -> Bool)?
        var onCompositionChange: ((Editor, Bool) -> Void)?
        private var isComposing = false

        func apply(fontSize: CGFloat) {
            let font = NSFont.systemFont(ofSize: fontSize)
            let style = NSMutableParagraphStyle()
            style.lineHeightMultiple = Theme.Size.translationLineHeight
            self.font = font
            defaultParagraphStyle = style
            typingAttributes = [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.labelColor]
            guard let storage = textStorage, storage.length > 0 else { return }
            let range = NSRange(location: 0, length: storage.length)
            storage.addAttributes([.font: font, .paragraphStyle: style], range: range)
        }

        override func keyDown(with event: NSEvent) {
            if !hasMarkedText(), event.modifierFlags.intersection([.command, .option, .control, .shift]) == .option,
                event.keyCode == 126 || event.keyCode == 125, onHistory?(event.keyCode == 126) == true { return }
            super.keyDown(with: event)
        }

        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            updateComposition()
        }

        override func unmarkText() {
            super.unmarkText()
            updateComposition()
        }

        override func insertText(_ string: Any, replacementRange: NSRange) {
            super.insertText(string, replacementRange: replacementRange)
            updateComposition()
        }

        private func updateComposition() {
            let composing = hasMarkedText()
            guard composing != isComposing else { return }
            isComposing = composing
            onCompositionChange?(self, composing)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.initialFirstResponder = self
            window?.makeFirstResponder(self)
        }
    }
}
