import AppKit
import Observation

@MainActor @Observable
final class ChatModel {
    private let launch: @MainActor (AgentProvider, URL, String?) throws -> AgentProcess
    private let store: ConversationStore
    private var process: AgentProcess?
    private var listener: Task<Void, Never>?
    private var generation = UUID()
    private var sentAttachment: String?
    private var root: URL?
    private(set) var provider = AgentProvider.codex
    private(set) var session: String?
    private(set) var messages: [ChatMessage] = []
    private(set) var failure: String?
    private(set) var busy = false
    private(set) var ready = false
    private(set) var activity = ""
    private(set) var permission: String?
    private(set) var revision = 0
    var draft = ""
    var attachment: String?

    init(store: ConversationStore = .shared,
         launch: @escaping @MainActor (AgentProvider, URL, String?) throws -> AgentProcess = {
             try AgentProcess(provider: $0, root: $1, session: $2)
         }) {
        self.store = store
        self.launch = launch
    }

    func open(_ directory: URL?, provider choice: AgentProvider? = nil) {
        stop()
        root = directory
        provider = choice ?? .codex
        session = nil
        messages = []
        failure = nil
        draft = ""
        attachment = nil
        ready = false
        guard let directory else {
            failure = String(localized: "Open a Nitrile project to use Agent.")
            return
        }
        Task { [weak self, generation, store] in
            do {
                let history = try await store.load(directory, provider: choice)
                guard let self, generation == self.generation else { return }
                self.provider = history.provider
                self.session = history.id
                self.messages = history.messages
                self.ready = true
            } catch {
                guard self?.generation == generation else { return }
                self?.failure = String(localized: "Open a folder with a valid Nitrile project file to use Agent.")
            }
        }
    }

    private func checkSavedDocuments(_ root: URL) throws {
        let prefix = root.standardizedFileURL.path + "/"
        for document in NSDocumentController.shared.documents where document.isDocumentEdited {
            if document.fileURL?.standardizedFileURL.path.hasPrefix(prefix) == true {
                throw AgentError(String(localized: "Save project edits before sending. The CLI can modify files on disk."))
            }
        }
    }

    private func checkProjectFile(_ root: URL) throws {
        let file = root.appendingPathComponent("Nitrile")
        if NSDocumentController.shared.document(for: file)?.isDocumentEdited == true {
            throw AgentError(String(localized: "Save the Nitrile project file before updating the conversation."))
        }
    }

    func clear() {
        guard let root, !busy else { return }
        stop()
        ready = false
        Task { [weak self, generation, provider, session, store] in
            guard let self else { return }
            do {
                try checkProjectFile(root)
                if session != nil { try await store.link(root, provider: provider, previous: session, id: nil) }
                guard self.generation == generation else { return }
                revision += 1
                open(root, provider: provider)
            } catch {
                guard self.generation == generation else { return }
                failure = error.localizedDescription
                ready = true
            }
        }
    }

    func openProvider(_ choice: AgentProvider) { open(root, provider: choice) }

    func reload() { open(root, provider: provider) }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root, ready, !busy, !text.isEmpty else { return }
        failure = nil
        do {
            try checkSavedDocuments(root)
            if process == nil {
                let cli = try launch(provider, root, session)
                process = cli
                listener = Task { [weak self, generation, events = cli.events] in
                    do {
                        for try await event in events {
                            guard let self, self.generation == generation else { return }
                            try await self.receive(event, root: root)
                        }
                    } catch {
                        guard let self, self.generation == generation else { return }
                        let failed = self.busy
                        self.stop()
                        if failed { self.failure = error.localizedDescription }
                    }
                }
            }
            busy = true
            activity = String(localized: "Working…")
            messages.append(ChatMessage(assistant: false, text: text, attached: attachment != nil))
            sentAttachment = attachment
            process?.send(text + (attachment.map { "\n\nAttached editor source:\n" + $0 } ?? ""))
            draft = ""
            attachment = nil
        } catch { failure = error.localizedDescription }
    }

    private func receive(_ event: AgentEvent, root: URL) async throws {
        guard busy else { return }
        let token = generation
        switch event {
        case .session(let id):
            if id != session {
                try checkProjectFile(root)
                try await store.link(root, provider: provider, previous: session, id: id)
                guard token == generation else { return }
                session = id
            }
        case .delta(let text):
            if messages.last?.assistant != true { messages.append(ChatMessage(assistant: true, text: "")) }
            messages[messages.count - 1].text += text
        case .activity(let label): activity = label
        case .permission(let detail): permission = detail
        case .complete:
            if let session {
                do { try await store.save(root, provider: provider, id: session, messages: messages) }
                catch {
                    guard token == generation else { return }
                    failure = String(localized: "Could not save local chat history. The CLI session is still linked.")
                }
            }
            guard token == generation else { return }
            sentAttachment = nil
            busy = false
            permission = nil
            revision += 1
        }
    }

    func answer(_ allow: Bool) {
        process?.answer(allow)
        permission = nil
    }

    func stop() {
        generation = UUID()
        listener?.cancel()
        listener = nil
        process?.close()
        process = nil
        permission = nil
        if busy {
            if messages.last?.assistant == true { messages.removeLast() }
            if let last = messages.last, !last.assistant {
                attachment = sentAttachment
                sentAttachment = nil
                draft = last.text
                messages.removeLast()
            }
            revision += 1
        }
        busy = false
    }
}

enum ChatPart: Equatable {
    case prose(String), code(String, String)

    static func parse(_ text: String) -> [Self] {
        var result: [Self] = []
        var language: String?
        var lines: [String] = []
        func flush() {
            let value = lines.joined(separator: "\n")
            if !value.isEmpty {
                result.append(language.map { .code($0, value) } ?? .prose(value))
            }
            lines.removeAll()
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("```") {
                flush()
                language = language == nil ? String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces) : nil
            } else { lines.append(line) }
        }
        flush()
        return result
    }
}
