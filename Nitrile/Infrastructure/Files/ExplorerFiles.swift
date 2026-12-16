import Foundation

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

    static func create(_ url: URL, directory: Bool) throws {
        if directory {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } else {
            try Data().write(to: url, options: .withoutOverwriting)
        }
    }

    static func relativePath(_ item: URL, root: URL) -> String {
        let prefix = root.standardizedFileURL.pathComponents
        let path = item.standardizedFileURL.pathComponents
        guard path.starts(with: prefix) else { return item.path }
        return path.count == prefix.count ? "." : path.dropFirst(prefix.count).joined(separator: "/")
    }

    static func contains(_ parent: URL, _ item: URL) -> Bool {
        item.standardizedFileURL.pathComponents.starts(with: parent.standardizedFileURL.pathComponents)
    }

    static func relocated(_ item: URL, from source: URL, to destination: URL?) -> URL? {
        guard contains(source, item) else { return item }
        guard let destination else { return nil }
        let suffix = relativePath(item, root: source)
        return suffix == "." ? destination : destination.appendingPathComponent(suffix)
    }

    static func renamed(_ source: URL, name: String) throws -> URL {
        try child(of: source.deletingLastPathComponent(), name: name, directory: source.hasDirectoryPath)
    }

    static func child(of parent: URL, name: String, directory: Bool) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return parent.appendingPathComponent(name, isDirectory: directory)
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
