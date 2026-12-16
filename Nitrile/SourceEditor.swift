import SwiftUI

@MainActor
final class SourceSelection {
    weak var view: NSTextView?

    func insert(_ snippet: String) {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
        view.insertText(snippet, replacementRange: view.selectedRange())
    }
}

struct SourceEditor: NSViewRepresentable {
    @Binding var text: String
    let selection: SourceSelection

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        view.textColor = .textColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        view.defaultParagraphStyle = paragraph
        view.string = text
        view.delegate = context.coordinator
        selection.view = view
        LatexHighlight.apply(to: view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = selection.view, view.string != text, !view.hasMarkedText() else { return }
        let caret = view.selectedRange().location
        view.string = text
        view.setSelectedRange(NSRange(location: min(caret, text.utf16.count), length: 0))
        LatexHighlight.apply(to: view)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        private var changed: NSRange?

        init(text: Binding<String>) { self.text = text }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange,
                      replacementString: String?) -> Bool {
            changed = replacementString.map { NSRange(location: range.location, length: $0.utf16.count) }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            LatexHighlight.apply(to: view, edit: changed)
            changed = nil
            text.wrappedValue = view.string
        }
    }
}

enum LatexHighlight {
    // Consume escaped characters before identifying comments and math delimiters.
    private static let tokens = try! NSRegularExpression(
        pattern: #"(\\(?:begin|end)\{[^{}\r\n%]*\})|(\\(?:\[|\]|\(|\))|\$+|[_^&])|(\\(?:[a-zA-Z@]+\*?|.))|(%[^\r\n]*)|([{}\[\]])"#
    )
    private static let palette: [NSColor] = [
        .systemIndigo, .systemPink, .systemBlue, .secondaryLabelColor, .systemPurple
    ]

    @MainActor
    static func apply(to view: NSTextView, edit: NSRange? = nil) {
        guard let layout = view.layoutManager else { return }
        let source = view.string
        let string = source as NSString
        let range: NSRange
        if let edit, NSMaxRange(edit) <= string.length {
            range = string.lineRange(for: edit)
        } else {
            range = NSRange(location: 0, length: string.length)
        }
        guard range.length > 0 else { return }
        // Temporary attributes never enter the .tex file or the undo stack.
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        tokens.enumerateMatches(in: source, range: range) { match, _, _ in
            guard let match else { return }
            for index in palette.indices where match.range(at: index + 1).location != NSNotFound {
                layout.addTemporaryAttribute(.foregroundColor, value: palette[index],
                                             forCharacterRange: match.range)
                break
            }
        }
    }
}
