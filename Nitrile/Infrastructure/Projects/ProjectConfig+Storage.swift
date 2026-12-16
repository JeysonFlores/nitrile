import Foundation

extension ProjectConfig {
    static func read(_ root: URL) throws -> Self {
        let data = try Data(contentsOf: root.appendingPathComponent("Nitrile"))
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func create(at root: URL, new: Bool) throws {
        let manager = FileManager.default
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let config = root.appendingPathComponent("Nitrile")
        let source = root.appendingPathComponent("main.tex")
        if new { try manager.createDirectory(at: root, withIntermediateDirectories: false) }
        var wroteConfig = false
        var wroteSource = false
        do {
            try data.write(to: config, options: .withoutOverwriting)
            wroteConfig = true
            if new {
                try Data(skeleton.utf8).write(to: source, options: .withoutOverwriting)
                wroteSource = true
            }
            try ConversationStore.shared.prepare(root)
        } catch {
            // A folder being adopted can already contain documents or a cache.
            if wroteSource { try? manager.removeItem(at: source) }
            if wroteConfig { try? manager.removeItem(at: config) }
            if new { _ = rmdir(root.path) }
            throw error
        }
    }

    static func root(containing file: URL) -> URL? {
        var folder = file.deletingLastPathComponent().standardizedFileURL
        while folder.path != "/" {
            if (try? folder.appendingPathComponent("Nitrile").resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                return folder
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    static func source(in root: URL) throws -> URL? {
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                                options: [.skipsHiddenFiles])
        let sources = files.filter {
            ["tex", "latex"].contains($0.pathExtension.lowercased()) &&
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        return sources.first { $0.lastPathComponent == "main.tex" } ?? sources.min { $0.path < $1.path }
    }
}
