import AppKit

enum ExplorerFiles {
    static func change(_ source: URL, to destination: URL?, copy: Bool = false) throws {
        let manager = FileManager.default
        if let destination {
            if copy { try manager.copyItem(at: source, to: destination) }
            else { try manager.moveItem(at: source, to: destination) }
        } else {
            try manager.trashItem(at: source, resultingItemURL: nil)
        }
    }

    static func relativePath(_ item: URL, root: URL) -> String {
        let prefix = root.standardizedFileURL.pathComponents
        let path = item.standardizedFileURL.pathComponents
        guard path.starts(with: prefix) else { return item.path }
        return path.dropFirst(prefix.count).joined(separator: "/")
    }

    static func contains(_ parent: URL, _ item: URL) -> Bool {
        item.standardizedFileURL.pathComponents.starts(with: parent.standardizedFileURL.pathComponents)
    }

    static func relocated(_ item: URL, from source: URL, to destination: URL?) -> URL? {
        guard contains(source, item) else { return item }
        guard let destination else { return nil }
        let suffix = relativePath(item, root: source)
        return suffix.isEmpty ? destination : destination.appendingPathComponent(suffix)
    }

    static func renamed(_ source: URL, name: String) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return source.deletingLastPathComponent().appendingPathComponent(name, isDirectory: source.hasDirectoryPath)
    }

    static func destination(for source: URL, in folder: URL, moving: Bool) throws -> URL {
        let manager = FileManager.default
        if contains(source.resolvingSymlinksInPath(), folder.resolvingSymlinksInPath()) {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let target = folder.appendingPathComponent(source.lastPathComponent, isDirectory: source.hasDirectoryPath)
        if moving || !manager.fileExists(atPath: target.path) { return target }
        let ext = source.hasDirectoryPath ? "" : source.pathExtension
        let stem = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        var index = 2
        while true {
            let name = "\(stem) \(index)" + (ext.isEmpty ? "" : "." + ext)
            let candidate = folder.appendingPathComponent(name, isDirectory: source.hasDirectoryPath)
            if !manager.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }
}

// Only a cut made in Nitrile can turn Paste into a move. Replacing the clipboard cancels it.
@MainActor
final class ExplorerClipboard {
    static let shared = ExplorerClipboard(board: .general)
    private let board: NSPasteboard
    private var cutChange: Int?

    init(board: NSPasteboard) { self.board = board }

    var file: URL? {
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              urls.count == 1 else { return nil }
        return urls.first
    }
    var moving: Bool { cutChange == board.changeCount }

    func put(_ url: URL, cut: Bool) {
        board.clearContents()
        board.writeObjects([url as NSURL])
        cutChange = cut ? board.changeCount : nil
    }

    func putPath(_ path: String) {
        board.clearContents()
        board.setString(path, forType: .string)
    }

    func finishMove(_ url: URL) {
        if moving && file == url { board.clearContents() }
    }
}

@MainActor
final class ExplorerMenu: NSObject {
    enum Action: Int, CaseIterable {
        case open, cut, copy, paste, copyPath, copyRelativePath, rename, delete, reveal

        func title(directory: Bool, expanded: Bool) -> String {
            switch self {
            case .open:
                if !directory { return String(localized: "Open") }
                return expanded ? String(localized: "Collapse") : String(localized: "Expand")
            case .cut: return String(localized: "Cut")
            case .copy: return String(localized: "Copy")
            case .paste: return String(localized: "Paste")
            case .copyPath: return String(localized: "Copy Path")
            case .copyRelativePath: return String(localized: "Copy Relative Path")
            case .rename: return String(localized: "Rename")
            case .delete: return String(localized: "Delete")
            case .reveal: return String(localized: "Reveal in Finder")
            }
        }
    }

    private var choice: Action?

    @objc private func selectItem(_ sender: NSMenuItem) {
        choice = Action(rawValue: sender.tag)
    }

    func present(directory: Bool, expanded: Bool) -> Action? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for action in Action.allCases {
            if [.cut, .copyPath, .rename, .reveal].contains(action) { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: action.title(directory: directory, expanded: expanded),
                                    action: #selector(selectItem), keyEquivalent: "")
            item.target = self
            item.tag = action.rawValue
            if action == .paste { item.isEnabled = ExplorerClipboard.shared.file != nil }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return choice
    }

    static func askName(_ url: URL) -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename “\(url.lastPathComponent)”")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = url.lastPathComponent
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    static func confirmTrash(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Move “\(url.lastPathComponent)” to the Trash?")
        alert.informativeText = url.path
        alert.addButton(withTitle: String(localized: "Move to Trash")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
