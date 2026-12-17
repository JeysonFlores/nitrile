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
    @AppStorage(EditorFont.familyKey) private var family = ""
    @AppStorage(EditorFont.key) private var size = EditorFont.defaultSize
    @Binding var text: String
    let selection: SourceSelection
    var readOnly = false
    var file: URL? = nil
    var issues: [Problem] = []
    var live: ([Problem]) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = SourceTextView.scrollableTextView()
        let view = scroll.documentView as! SourceTextView
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        view.drawsBackground = false
        view.isRichText = false
        view.isEditable = !readOnly
        view.allowsUndo = !readOnly
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 4, height: 12)
        context.coordinator.applyFont(family, size: size, to: view)
        view.textColor = .textColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        view.defaultParagraphStyle = paragraph
        view.string = text
        if !readOnly { context.coordinator.completion = makeCompletionProvider() }
        view.delegate = context.coordinator
        let ruler = LineRuler(scrollView: scroll, orientation: .verticalRuler)
        ruler.clipsToBounds = true
        ruler.clientView = view
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        view.refreshLines()
        selection.view = view
        context.coordinator.language = EditorLanguage(file: file)
        context.coordinator.language.apply(to: view)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        context.coordinator.completion?.setFile(file)
        guard let view = scroll.documentView as? SourceTextView else { return }
        let editable = !readOnly && context.environment.isEnabled
        if view.isEditable != editable {
            view.isEditable = editable
            if !editable { context.coordinator.completion?.dismiss() }
        }
        context.coordinator.applyFont(family, size: size, to: view)
        let language = EditorLanguage(file: file)
        let switched = context.coordinator.language != language
        context.coordinator.language = language
        if view.string != text, !view.hasMarkedText() {
            context.coordinator.completion?.dismiss()
            let caret = view.selectedRange().location
            view.string = text
            view.refreshLines()
            view.setSelectedRange(NSRange(location: min(caret, text.utf16.count), length: 0))
            language.apply(to: view)
        } else if switched {
            language.apply(to: view)
        }
        view.updateMarks(issues.filter { $0.belongs(to: file) })
        context.coordinator.completion?.reportIssues { [weak view] reports in
            guard view?.string == text else { return }
            live(reports.map { issue in
                var located = issue
                located.file = file
                return located
            })
        }
        context.coordinator.completion?.synchronize(text)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.completion?.stop()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var language = EditorLanguage.latex
        var completion: EditorCompletionProvider?

        func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
            completion?.handle(command, in: view) ?? false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            if let view = notification.object as? NSTextView {
                view.enclosingScrollView?.verticalRulerView?.needsDisplay = true
                completion?.selectionChanged(view)
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            completion?.dismiss()
        }

        var text: Binding<String>
        private var changed: NSRange?
        private var appliedFamily: String?
        private var appliedSize: Int?

        // NSTextView.font can report the fallback font of the first character.
        @MainActor func applyFont(_ family: String, size: Int, to view: NSTextView) {
            guard appliedFamily != family || appliedSize != size else { return }
            view.font = EditorFont.resolve(family: family, size: size)
            (view as? SourceTextView)?.refreshGutter()
            appliedFamily = family
            appliedSize = size
        }

        init(text: Binding<String>) { self.text = text }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange,
                      replacementString: String?) -> Bool {
            changed = replacementString.map { NSRange(location: range.location, length: $0.utf16.count) }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            (view as? SourceTextView)?.refreshLines()
            language.apply(to: view, edit: changed)
            changed = nil
            text.wrappedValue = view.string
            completion?.changed(view, manual: false)
        }
    }
}
