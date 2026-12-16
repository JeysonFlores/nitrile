import AppKit

struct ProjectRequest: Identifiable {
    let root: URL
    let new: Bool
    var id: URL { root }

    @MainActor static func choose(new: Bool, directory: URL? = nil) -> Self? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = directory
        panel.prompt = new ? String(localized: "Choose Parent Folder") : String(localized: "Open Project")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        if !new { return Self(root: folder, new: false) }

        let prompt = NSAlert()
        prompt.messageText = String(localized: "Name your project")
        prompt.informativeText = folder.path
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = String(localized: "Project name")
        prompt.accessoryView = field
        prompt.window.initialFirstResponder = field
        prompt.addButton(withTitle: String(localized: "Continue"))
        prompt.addButton(withTitle: String(localized: "Cancel"))
        while prompt.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let root = folder.appendingPathComponent(name, isDirectory: true)
            if !name.isEmpty, ![".", ".."].contains(name), !name.contains("/"),
               !FileManager.default.fileExists(atPath: root.path) {
                return Self(root: root, new: true)
            }
            prompt.informativeText = String(localized: "Enter a valid name for a new folder.")
        }
        return nil
    }
}
