import Foundation
import CryptoKit

// Only the session pointer belongs in the project. Keep the display cache local.
actor ConversationStore {
    static let shared = ConversationStore()
    private let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Nitrile/Conversations")) {
        self.directory = directory
    }

    struct History {
        let provider: AgentProvider
        let id: String?
        var messages: [ChatMessage] = []
    }

    private func cache(_ root: URL, _ provider: AgentProvider, _ id: String) -> URL {
        let identity = [root.standardizedFileURL.path, provider.rawValue, id].joined(separator: "\u{0}")
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest + ".json")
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
            let path = cache(root, choice, id)
            let modified = (try? path.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if selected.id == nil || modified > latest {
                latest = modified
                selected = History(provider: choice, id: id)
            }
        }
        if let id = selected.id, let data = try? Data(contentsOf: cache(root, selected.provider, id)) {
            selected.messages = (try? JSONDecoder().decode([ChatMessage].self, from: data)) ?? []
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
                if id == nil, let previous { try? FileManager.default.removeItem(at: cache(root, provider, previous)) }
            } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
    }

    func save(_ root: URL, provider: AgentProvider, id: String, messages: [ChatMessage]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(messages).write(to: cache(root, provider, id), options: .atomic)
    }
}
