import AppKit
import Observation

@MainActor @Observable
final class ChatModel {
    private let launch: @MainActor (AgentProvider, URL, String?) throws -> AgentProcess
    private let codex: CodexHistory?
    @ObservationIgnored private var sync: Task<Void, Never>?
    private var firstPosition = 0
    private(set) var hasNewer = false
    private(set) var paging = false
    private(set) var syncing = false
    var hasOlder: Bool { firstPosition > 0 }
    private(set) var jumpToEnd = 0
    private let store: ConversationStore
    private var process: AgentProcess?
    private var listener: Task<Void, Never>?
    private let inactivityTimeout: Duration
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var lastProgress = ContinuousClock.now
    private var generation = UUID()
    private(set) var streamingID: UUID?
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

    init(store: ConversationStore = .shared, codex: CodexHistory? = CodexHistory(),
         inactivityTimeout: Duration = .seconds(120),
         launch: @escaping @MainActor (AgentProvider, URL, String?) throws -> AgentProcess = {
             try AgentProcess(provider: $0, root: $1, session: $2)
         }) {
        self.codex = codex
        self.inactivityTimeout = inactivityTimeout
        self.store = store
        self.launch = launch
    }

    func open(_ directory: URL?, provider choice: AgentProvider? = nil) {
        stop()
        root = directory
        provider = choice ?? .codex
        session = nil
        install(TranscriptPage())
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
                self.install(history.page)
                self.synchronize()
                self.ready = true
            } catch {
                guard self?.generation == generation else { return }
                self?.failure = error.localizedDescription
            }
        }
    }

    private func install(_ page: TranscriptPage) {
        messages = page.messages
        firstPosition = page.start
        hasNewer = page.newer
        jumpToEnd += 1
    }

    private func synchronize() {
        guard let codex, provider == .codex, let root, let session else { return }
        syncing = true
        sync = Task { [weak self, generation, store] in
            defer {
                if self?.generation == generation, !Task.isCancelled { self?.syncing = false }
            }
            do {
                let path = try store.databaseURL(root)
                let changed = try await codex.synchronize(root: root, id: session, database: path) { [weak self] latest in
                    await self?.preview(latest, token: generation)
                }
                guard changed, let self, generation == self.generation, !Task.isCancelled else { return }
                let page = try await store.page(root, provider: .codex, id: session,
                                                limit: max(messages.count, TranscriptPage.size))
                guard generation == self.generation, !Task.isCancelled, !busy, !paging else { return }
                if !hasNewer { install(page) }
            } catch {
                // Offline, incompatible CLI or missing session. Local history stays usable.
                guard let self, !Task.isCancelled, generation == self.generation, messages.isEmpty else { return }
                failure = String(localized: "Codex history unavailable. Reload Chat to retry or send a message to resume.")
            }
        }
    }

    private func preview(_ latest: [ChatMessage], token: UUID) {
        guard generation == token, !Task.isCancelled, messages.isEmpty, !busy else { return }
        install(TranscriptPage(messages: latest, total: latest.count))
    }

    enum Direction { case older, newer, latest }

    func load(_ direction: Direction) async {
        guard let root, let session, ready, !busy, !paging else { return }
        guard direction != .older || hasOlder, direction != .newer || hasNewer else { return }
        cancelSync()
        let token = generation
        paging = true
        defer { if token == generation { paging = false } }
        do {
            let page = try await store.page(root, provider: provider, id: session,
                                            before: direction == .older ? firstPosition : nil,
                                            after: direction == .newer ? firstPosition + messages.count : nil)
            guard token == generation else { return }
            switch direction {
            case .latest: install(page)
            case .older:
                messages = Array((page.messages + messages).prefix(TranscriptPage.window))
                firstPosition = page.start
                hasNewer = firstPosition + messages.count < page.total
            case .newer:
                messages = Array((messages + page.messages).suffix(TranscriptPage.window))
                firstPosition = page.end - messages.count
                hasNewer = page.newer
            }
        } catch {
            if token == generation { failure = String(localized: "Could not load more messages.") }
        }
    }

    private func cancelSync() {
        sync?.cancel()
        sync = nil
        syncing = false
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
        guard let root, ready, !busy, !paging, !text.isEmpty else { return }
        cancelSync()
        if hasNewer {
            Task { [weak self, generation] in
                await self?.load(.latest)
                guard let self, generation == self.generation, !hasNewer else { return }
                send()
            }
            return
        }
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
            streamingID = nil
            busy = true
            watchProgress()
            activity = String(localized: "Working…")
            messages.append(ChatMessage(assistant: false, text: text, attached: attachment != nil))
            sentAttachment = attachment
            process?.send(text + (attachment.map { "\n\nAttached editor source:\n" + $0 } ?? ""))
            draft = ""
            attachment = nil
        } catch { failure = error.localizedDescription }
    }

    // A silent CLI must not leave the composer locked. Sleep once per idle
    // interval instead of creating a new task for every streamed token.
    private func watchProgress() {
        watchdog?.cancel()
        lastProgress = .now
        watchdog = Task { [weak self, inactivityTimeout, lastProgress] in
            var deadline = lastProgress + inactivityTimeout
            while !Task.isCancelled {
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                guard !Task.isCancelled, let self, busy, permission == nil else { return }
                deadline = self.lastProgress + inactivityTimeout
                if deadline <= .now {
                    stop()
                    failure = String(localized: "No response from \(provider.title). Check the CLI and its sign-in, then retry.")
                    return
                }
            }
        }
    }

    private func receive(_ event: AgentEvent, root: URL) async throws {
        guard busy else { return }
        lastProgress = .now
        let token = generation
        switch event {
        case .session(let id):
            if id != session {
                try checkProjectFile(root)
                try await store.link(root, provider: provider, previous: session, id: id)
                guard token == generation else { return }
                session = id
            }
        case .messageBoundary:
            streamingID = nil
        case .delta(let text):
            guard !text.isEmpty else { return }
            // Wait for visible text so tool and reasoning events never create empty bubbles.
            if streamingID == nil {
                messages.append(ChatMessage(assistant: true, text: text))
                streamingID = messages.last?.id
            } else {
                messages[messages.count - 1].text += text
            }
        case .activity(let label): activity = label
        case .permission(let detail):
            watchdog?.cancel()
            permission = detail
        case .complete:
            streamingID = nil
            if let session, let start = messages.lastIndex(where: { !$0.assistant }) {
                do { try await store.append(root, provider: provider, id: session, messages: Array(messages[start...])) }
                catch {
                    guard token == generation else { return }
                    failure = String(localized: "Could not save local chat history. The CLI session is still linked.")
                }
            }
            guard token == generation else { return }
            if messages.count > TranscriptPage.window {
                firstPosition += messages.count - TranscriptPage.window
                messages.removeFirst(messages.count - TranscriptPage.window)
            }
            sentAttachment = nil
            watchdog?.cancel()
            busy = false
            permission = nil
            revision += 1
        }
    }

    func answer(_ allow: Bool) {
        guard permission != nil else { return }
        watchProgress()
        process?.answer(allow)
        permission = nil
    }

    func stop() {
        cancelSync()
        paging = false
        streamingID = nil
        watchdog?.cancel()
        generation = UUID()
        listener?.cancel()
        listener = nil
        process?.close()
        process = nil
        permission = nil
        if busy {
            while messages.last?.assistant == true { messages.removeLast() }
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
