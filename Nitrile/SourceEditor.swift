import SwiftUI

@MainActor
protocol EditorCompletionProvider: AnyObject {
    func setFile(_ url: URL?)
    func synchronize(_ text: String)
    func reportIssues(_ receive: @escaping ([Problem]) -> Void)
    func changed(_ view: NSTextView, manual: Bool)
    func selectionChanged(_ view: NSTextView)
    func handle(_ command: Selector, in view: NSTextView) -> Bool
    func dismiss()
    func stop()
}

#if NITRILE_AUTOCOMPLETE
import TexCompletion
extension CompletionController: EditorCompletionProvider {
    func reportIssues(_ receive: @escaping ([Problem]) -> Void) {
        diagnostics = { issues in
            receive(issues.map {
                Problem(line: $0.line, start: $0.start, end: $0.end, message: $0.message,
                        warning: $0.warning, origin: "TexLab")
            })
        }
    }
}
#endif

@MainActor
private func makeCompletionProvider() -> EditorCompletionProvider? {
    #if NITRILE_AUTOCOMPLETE
    return CompletionController()
    #else
    return nil
    #endif
}

enum EditorFont {
    static let key = "editor.fontSize"
    static let familyKey = "editor.fontFamily"
    static let defaultSize = 12

    @MainActor
    static func resolve(family: String, size: Int) -> NSFont {
        if !family.isEmpty, let font = NSFontManager.shared.font(
            withFamily: family, traits: [], weight: 5, size: CGFloat(size)
        ) { return font }
        return .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    static let sizes = 8...48
}

struct EditorSettings: View {
    @AppStorage(EditorFont.familyKey) private var family = ""
    @AppStorage(EditorFont.key) private var size = EditorFont.defaultSize

    var body: some View {
        Form {
            Picker("Font", selection: $family) {
                Text("System Monospaced").tag("")
                Divider()
                ForEach(NSFontManager.shared.availableFontFamilies.sorted {
                    $0.localizedStandardCompare($1) == .orderedAscending
                }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(.menu)
            LabeledContent("Font size") {
                Stepper("\(size) pt", value: $size, in: EditorFont.sizes)
                    .monospacedDigit().fixedSize()
            }
            Text(verbatim: #"\section{A}"#)
                .font(Font(EditorFont.resolve(family: family, size: size)))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            Button("Reset to \(EditorFont.defaultSize) pt") { size = EditorFont.defaultSize }
                .disabled(size == EditorFont.defaultSize)
        }
        .formStyle(.grouped)
    }
}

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
        LatexHighlight.apply(to: view)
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
        if view.string != text, !view.hasMarkedText() {
            context.coordinator.completion?.dismiss()
            let caret = view.selectedRange().location
            view.string = text
            view.refreshLines()
            view.setSelectedRange(NSRange(location: min(caret, text.utf16.count), length: 0))
            LatexHighlight.apply(to: view)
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
            LatexHighlight.apply(to: view, edit: changed)
            changed = nil
            text.wrappedValue = view.string
            completion?.changed(view, manual: false)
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
