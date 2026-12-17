import AppKit
import SwiftUI

@MainActor
public final class CompletionController {
    private let executable: URL
    private var client: Client?
    private var file: URL?
    private var request: Task<Void, Never>?
    private var synchronization: Task<Void, Never>?
    private var lastText: String?
    private var generation = UUID()
    public var diagnostics: (([LiveDiagnostic]) -> Void)?
    private weak var editor: NSTextView?
    private var caret: Int?
    private var items: [Suggestion] = []
    private var selected = 0
    private var applying = false
    private var popup: NSPanel?

    public init?(bundle: Bundle = .main) {
        let path = bundle.bundleURL.appendingPathComponent("Contents/Helpers/texlab")
        guard FileManager.default.isExecutableFile(atPath: path.path) else { return nil }
        executable = path
    }

    public func setFile(_ url: URL?) {
        guard file != url else { return }
        stop()
        file = url
    }

    private func connection() -> Client {
        if let client { return client }
        let session = generation
        let connection = Client(executable: executable, file: file) { [weak self] text, issues in
            Task { @MainActor in
                guard let self, self.generation == session, self.lastText == text else { return }
                self.diagnostics?(issues)
            }
        }
        client = connection
        return connection
    }

    public func synchronize(_ text: String) {
        guard lastText != text else { return }
        lastText = text
        synchronization?.cancel()
        let client = connection()
        let previous = request
        synchronization = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
                await previous?.value
                try Task.checkCancellation()
                try await client.synchronize(text: text)
            } catch {
                if !Task.isCancelled { self?.stop() }
            }
        }
    }

    public func stop() {
        synchronization?.cancel()
        synchronization = nil
        lastText = nil
        generation = UUID()
        dismiss()
        if let client { Task { await client.stop() } }
        client = nil
        request = nil
    }

    public func dismiss() {
        request?.cancel()
        caret = nil
        items = []
        if let popup { popup.parent?.removeChildWindow(popup) }
        popup?.orderOut(nil)
        popup = nil
    }

    public func selectionChanged(_ view: NSTextView) {
        guard let caret else { return }
        if view.selectedRange() != NSRange(location: caret, length: 0) { dismiss() }
    }

    public func changed(_ view: NSTextView, manual: Bool = false) {
        dismiss()
        synchronize(view.string)
        guard !applying, !view.hasMarkedText(), view.selectedRange().length == 0,
              view.window?.firstResponder === view else { return }
        let index = view.selectedRange().location
        let string = view.string as NSString
        let start = max(0, index - 160)
        let prefix = string.substring(with: NSRange(location: start, length: index - start))
        let bibTrigger = file?.texLanguage == .bibtex &&
            prefix.range(of: #"(?:@[a-zA-Z]*|(?:^|[,\n])[ \t]*[a-zA-Z][a-zA-Z0-9_-]*)$"#,
                         options: .regularExpression) != nil
        guard manual || bibTrigger || prefix.range(of: #"\\(?:[a-zA-Z@]*|[a-zA-Z@]+\*?(?:\[[^\]\n]*\])?\{[^{}\n]*)$"#,
                                     options: .regularExpression) != nil else { return }
        editor = view
        caret = index
        let previous = request
        let snapshot = view.string
        let client = connection()
        request = Task { [weak self, weak view] in
            do {
                // Even a cancelled debounce must wait for its predecessor.
                await previous?.value
                if !manual { try await Task.sleep(for: .milliseconds(140)) }
                try Task.checkCancellation()
                let results = try await client.suggestions(text: snapshot, caret: index)
                guard !Task.isCancelled, let self, let view, !results.isEmpty,
                      view.window?.firstResponder === view, view.string == snapshot,
                      view.selectedRange() == NSRange(location: index, length: 0) else { return }
                self.items = results
                self.selected = 0
                self.present(view)
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled {
                    self?.stop()
                    NSLog("%@", String(localized: "TexLab completion unavailable: \(error.localizedDescription)"))
                }
            }
        }
    }

    public func handle(_ command: Selector, in view: NSTextView) -> Bool {
        if command == #selector(NSTextView.complete(_:)) {
            changed(view, manual: true)
            return true
        }
        guard !items.isEmpty else { return false }
        switch command {
        case #selector(NSResponder.moveDown(_:)): selected = (selected + 1) % items.count
        case #selector(NSResponder.moveUp(_:)): selected = (selected + items.count - 1) % items.count
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            accept(selected)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        default: return false
        }
        present(view)
        return true
    }

    private func accept(_ index: Int) {
        guard let editor, let caret, editor.selectedRange() == NSRange(location: caret, length: 0),
              items.indices.contains(index) else { return }
        let suggestion = items[index]
        let source = editor.string as NSString
        let range = suggestion.range
        guard NSMaxRange(range) <= source.length else { return }
        let end = NSMaxRange(range)
        let existingBrace = end < source.length && source.substring(with: NSRange(location: end, length: 1)) == "{"
        var replacement = suggestion.text
        var insertionPoint = range.location + replacement.utf16.count
        switch suggestion.kind {
        case .plain:
            break
        case .field:
            let tail = source.substring(with: NSRange(location: end, length: source.lineRange(
                for: NSRange(location: end, length: 0)).upperBound - end)) as NSString
            let assignment = tail.range(of: #"^[ \t]*=[ \t]*[{"]?"#, options: .regularExpression)
            if assignment.location == NSNotFound {
                replacement += " = {}"
                insertionPoint += 4
            } else {
                insertionPoint += assignment.length
            }
        case .entry, .command:
            if replacement.hasSuffix("{}") {
                insertionPoint -= 1
            } else {
                let existingParen = suggestion.kind == .entry && end < source.length && source.character(at: end) == 40
                if !existingBrace && !existingParen { replacement += "{}" }
                insertionPoint += 1
            }
        }
        dismiss()
        applying = true
        defer { applying = false }
        editor.breakUndoCoalescing()
        editor.insertText(replacement, replacementRange: range)
        editor.setSelectedRange(NSRange(location: insertionPoint, length: 0))
        editor.breakUndoCoalescing()
    }

    private func present(_ view: NSTextView) {
        guard let window = view.window, let screen = window.screen else { return }
        let anchor = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        let panel = popup ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
        let count = min(8, items.count)
        let first = min(max(0, selected - 4), items.count - count)
        let bounds = screen.visibleFrame
        let height = CGFloat(count * 24 + 8)
        let x = max(bounds.minX, min(anchor.minX, bounds.maxX - 280))
        let y = anchor.minY - height >= bounds.minY ? anchor.minY - height : anchor.maxY
        panel.setFrame(NSRect(x: x, y: y, width: 280, height: height), display: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.contentView = NSHostingView(rootView: SuggestionList(
            items: items[first..<(first + count)], selected: selected,
            choose: { [weak self] in self?.accept($0) }))
        if popup == nil { window.addChildWindow(panel, ordered: .above) }
        popup = panel
        panel.orderFront(nil)
    }
}

private struct SuggestionList: View {
    let items: ArraySlice<Suggestion>
    let selected: Int
    let choose: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                Button { choose(index) } label: {
                    Text(items[index].label)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(1).padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                        .foregroundStyle(index == selected ? Color.white : .primary)
                        .background(index == selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}
