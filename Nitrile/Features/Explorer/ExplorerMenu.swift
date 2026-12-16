import AppKit

@MainActor
enum ExplorerMenu {
    enum Action: Int {
        case open, cut, copy, paste, copyPath, copyRelativePath, createFolder, createFile, rename, delete, reveal

        static func options(directory: Bool, root: Bool = false) -> [Action] {
            if directory {
                let common: [Action] = [.copyPath, .copyRelativePath, .createFolder, .createFile]
                return root ? common : common + [.rename, .delete]
            }
            return [.open, .cut, .copy, .paste, .copyPath, .copyRelativePath, .rename, .delete, .reveal]
        }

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
            case .createFolder: return String(localized: "Create Folder")
            case .createFile: return String(localized: "Create File")
            case .rename: return String(localized: "Rename")
            case .delete: return String(localized: "Delete")
            case .reveal: return String(localized: "Reveal in Finder")
            }
        }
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
