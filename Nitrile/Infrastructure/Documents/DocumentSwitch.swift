import AppKit
import UniformTypeIdentifiers

@MainActor
enum DocumentSwitch {
    static func prepare(for url: URL, document native: NSDocument, type: String, view: NSTextView) async throws -> Bool {
        // Validate before asking to leave the current document.
        try await Task.detached(priority: .userInitiated) {
            let data = try Data(contentsOf: url)
            guard !data.contains(0), String(data: data, encoding: .utf8) != nil else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
        }.value
        guard view.window != nil else { return false }
        view.unmarkText()
        if native.isDocumentEdited {
            let prompt = NSAlert()
            prompt.messageText = String(localized: "Save changes to “\(native.displayName ?? String(localized: "Untitled"))” before switching?")
            prompt.addButton(withTitle: String(localized: "Save"))
            prompt.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
            guard prompt.runModal() == .alertFirstButtonReturn else { return false }
            let destination: URL
            if let existing = native.fileURL {
                destination = existing
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [Manuscript.latex]
                panel.nameFieldStringValue = String(localized: "Untitled") + ".tex"
                guard panel.runModal() == .OK, let chosen = panel.url else { return false }
                destination = chosen
            }
            try await native.save(to: destination, ofType: type, for: .saveOperation)
            guard !native.isDocumentEdited, view.window != nil else { return false }
        }
        return true
    }
}
