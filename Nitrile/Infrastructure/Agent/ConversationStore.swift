import Foundation
import CryptoKit

// The project JSON holds provider links. All display history shares one hidden database.
actor ConversationStore {
    static let shared = ConversationStore()
    private let legacyDirectory: URL

    init(legacyDirectory: URL = URL.applicationSupportDirectory.appending(path: "Nitrile/Conversations")) {
        self.legacyDirectory = legacyDirectory
    }

    struct History {
        let provider: AgentProvider
        let id: String?
        var page = TranscriptPage()
    }

    private func legacyCache(_ root: URL, _ provider: AgentProvider, _ id: String) -> URL {
        let identity = [root.standardizedFileURL.path, provider.rawValue, id].joined(separator: "\u{0}")
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return legacyDirectory.appendingPathComponent(digest + ".json")
    }

    nonisolated func prepare(_ root: URL) throws {
        try TranscriptDatabase.prepare(at: databaseURL(root))
    }

    nonisolated func databaseURL(_ root: URL) throws -> URL {
        let manager = FileManager.default
        let directory = root.resolvingSymlinksInPath().appendingPathComponent(".nitrile", isDirectory: true)
        if !manager.fileExists(atPath: directory.path) {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else {
            throw AgentError(String(localized: "The project’s .nitrile path must be a directory inside the project."))
        }

        let ignore = directory.appendingPathComponent(".gitignore")
        let rules = "/cache.db\n/cache.db-*\n"
        if !manager.fileExists(atPath: ignore.path) {
            try Data((rules + "/.gitignore\n").utf8).write(to: ignore, options: .withoutOverwriting)
        } else {
            let attributes = try ignore.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
                throw CocoaError(.fileWriteNoPermission)
            }
            let existing = try Data(contentsOf: ignore)
            if existing.range(of: Data(rules.utf8)) == nil {
                let handle = try FileHandle(forWritingTo: ignore)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(("\n" + rules).utf8))
            }
        }
        return directory.appendingPathComponent("cache.db")
    }

    private func database(_ root: URL, _ provider: AgentProvider, _ id: String) throws -> TranscriptDatabase {
        let db = try TranscriptDatabase(databaseURL(root), provider: provider, id: id)
        let json = legacyCache(root, provider, id)
        let sqlite = json.deletingPathExtension().appendingPathExtension("sqlite")
        let manager = FileManager.default
        let source = manager.fileExists(atPath: sqlite.path) ? sqlite : json
        if manager.fileExists(atPath: source.path), try db.migrate(from: source) {
            try? manager.removeItem(at: source)
        }
        return db
    }

    func page(_ root: URL, provider: AgentProvider, id: String, before: Int? = nil,
              after: Int? = nil, limit: Int = TranscriptPage.size) throws -> TranscriptPage {
        try database(root, provider, id).page(before: before, after: after, limit: limit)
    }

    private func project(_ root: URL) throws -> [String: Any] {
        let url = root.appendingPathComponent("Nitrile")
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              json["formulas"] is String, json["custom"] is [String: Any],
              json["agent"] == nil || json["agent"] is [String: Any] else {
            throw AgentError(String(localized: "Invalid Nitrile project file."))
        }
        return json
    }

    func load(_ root: URL, provider: AgentProvider?) throws -> History {
        let agents = try project(root)["agent"] as? [String: Any] ?? [:]
        var selected = History(provider: provider ?? .codex, id: nil)
        var latest = Date.distantPast
        for choice in provider.map({ [$0] }) ?? AgentProvider.allCases {
            guard let record = agents[choice.rawValue] as? [String: Any],
                  let id = record["conversation_id"] as? String, !id.isEmpty else { continue }
            let modified = try database(root, choice, id).modified()
            if selected.id == nil || modified > latest {
                latest = modified
                selected = History(provider: choice, id: id)
            }
        }
        if let id = selected.id {
            selected.page = try page(root, provider: selected.provider, id: id)
        } else if provider == nil {
            // Projects created before the cache existed may have no session links.
            try prepare(root)
        }
        return selected
    }

    func link(_ root: URL, provider: AgentProvider, previous: String?, id: String?) throws {
        let file = root.appendingPathComponent("Nitrile")
        var failure: Error?
        var coordination: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &coordination) { url in
            do {
                var json = try project(root)
                var agents = json["agent"] as? [String: Any] ?? [:]
                var record = agents[provider.rawValue] as? [String: Any] ?? [:]
                guard record["conversation_id"] as? String == previous else {
                    throw AgentError(String(localized: "The conversation changed in another window. Reload the chat."))
                }
                record["conversation_id"] = id
                agents[provider.rawValue] = record.isEmpty ? nil : record
                json["agent"] = agents
                let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: url, options: .atomic)
                if id == nil, let previous {
                    try database(root, provider, previous).remove()
                }
            } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
    }

    func append(_ root: URL, provider: AgentProvider, id: String, messages: [ChatMessage]) throws {
        try database(root, provider, id).append(messages)
    }
}
