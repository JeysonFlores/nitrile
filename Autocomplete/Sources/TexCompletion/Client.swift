import Foundation
import LanguageClient
import LanguageServerProtocol
import JSONRPC
import ProcessEnv

public struct LiveDiagnostic: Sendable {
    public let line: Int
    public let start: Int
    public let end: Int?
    public let message: String
    public let warning: Bool
}

struct Suggestion: Sendable {
    let label: String
    let text: String
    let range: NSRange
    enum Kind { case plain, command, entry, field }
    let kind: Kind
}

extension URL {
    var texLanguage: LanguageIdentifier {
        pathExtension.lowercased() == "bib" ? .bibtex : .latex
    }
}

// One server per open source editor.
actor Client {
    private let executable: URL
    private let file: URL
    private var process: Process?
    private var server: InitializingServer?
    private var events: Task<Void, Never>?
    private var pendingWrite: Task<Void, Error>?
    private var version = 0
    private var stopped = false
    private var snapshot: String?
    private let report: @Sendable (String, [LiveDiagnostic]) -> Void

    init(executable: URL, file: URL?,
         report: @escaping @Sendable (String, [LiveDiagnostic]) -> Void = { _, _ in }) {
        self.report = report
        self.executable = executable
        self.file = file ?? FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("Untitled.tex")
    }

    private func start() throws -> InitializingServer {
        if let server, process?.isRunning == true { return server }
        let root = file.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/Library/TeX/texbin:/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        let params = Process.ExecutionParameters(path: executable.path, environment: environment,
            currentDirectoryURL: FileManager.default.fileExists(atPath: root.path) ? root : nil)
        let pair: (channel: DataChannel, process: Process) = try DataChannel.localProcessChannel(
            parameters: params, terminationHandler: {})
        process = pair.process
        let server = InitializingServer(server: JSONRPCServerConnection(dataChannel: pair.channel)) {
            InitializeParams(processId: Int(ProcessInfo.processInfo.processIdentifier),
                             locale: nil, rootPath: nil, rootUri: root.absoluteString,
                             initializationOptions: nil, capabilities: ClientCapabilities(workspace: nil, textDocument: nil, window: nil, general: nil, experimental: nil),
                             trace: nil, workspaceFolders: nil)
        }
        events?.cancel()
        let stream = server.eventSequence
        events = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled else { return }
                if case .notification(.textDocumentPublishDiagnostics(let params)) = event {
                    await self?.receive(params)
                }
            }
        }
        self.server = server
        version = 0
        snapshot = nil
        return server
    }

    private func receive(_ params: PublishDiagnosticsParams) {
        guard !stopped, let snapshot,
              URL(string: params.uri)?.standardizedFileURL == file.standardizedFileURL,
              params.version == nil || params.version == version else { return }
        let issues = params.diagnostics.compactMap { diagnostic -> LiveDiagnostic? in
            guard diagnostic.severity != .hint, diagnostic.severity != .information else { return nil }
            let start = diagnostic.range.start, end = diagnostic.range.end
            return LiveDiagnostic(line: start.line + 1, start: start.character,
                                  end: start.line == end.line ? end.character : nil,
                                  message: diagnostic.message, warning: diagnostic.severity == .warning)
        }
        report(snapshot, issues)
    }

    func synchronize(text: String) async throws {
        guard !stopped, !Task.isCancelled else { return }
        // Actor methods are reentrant at await points. Let each write finish,
        // even when the keystroke that started the handshake gets superseded.
        let previous = pendingWrite
        let write = Task {
            try await previous?.value
            try await self.sendDocument(text)
        }
        pendingWrite = write
        try await write.value
    }

    private func sendDocument(_ text: String) async throws {
        guard !stopped else { return }
        let server = try start()
        guard snapshot != text else { return }
        snapshot = text
        let uri = file.absoluteString
        // TexLab needs a token boundary after an unfinished command at EOF.
        let source = text.hasSuffix("\n") ? text : text + "\n"
        version += 1
        if version == 1 {
            let item = TextDocumentItem(uri: uri, languageId: file.texLanguage, version: version, text: source)
            try await server.textDocumentDidOpen(.init(textDocument: item))
        } else {
            let change = TextDocumentContentChangeEvent(range: nil, rangeLength: nil, text: source)
            try await server.textDocumentDidChange(.init(uri: uri, version: version, contentChange: change))
        }
    }

    func suggestions(text: String, caret: Int) async throws -> [Suggestion] {
        guard !stopped, !Task.isCancelled, caret >= 0, caret <= text.utf16.count else { return [] }
        try await synchronize(text: text)
        try Task.checkCancellation()
        guard let server, snapshot == text else { return [] }
        let uri = file.absoluteString
        let prefix = text.utf16.prefix(caret)
        let line = prefix.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        let column = prefix.reversed().prefix(while: { $0 != 10 }).count
        let position = Position(line: line, character: column)
        let response = try await server.completion(.init(uri: uri, position: position,
                                                        triggerKind: .invoked, triggerCharacter: nil))
        let items: [CompletionItem]
        switch response {
        case .optionA(let array): items = array
        case .optionB(let list): items = list.items
        case nil: return []
        }
        let string = text as NSString
        return items.compactMap { item in
            guard case .optionA(let edit) = item.textEdit else { return nil }
            let start = edit.range.start, end = edit.range.end
            guard start.line == line, end.line == line, start.character >= 0,
                  start.character <= column, end.character >= column,
                  end.character <= string.length - (caret - column) else { return nil }
            let range = NSRange(location: caret - column + start.character,
                                length: end.character - start.character)
            let kind: Suggestion.Kind
            if range.location > 0 && string.character(at: range.location - 1) == 92 {
                kind = .command
            } else if file.texLanguage == .bibtex {
                kind = edit.newText.hasPrefix("@") ? .entry : .field
            } else {
                kind = .plain
            }
            guard kind != .plain || string.substring(with: range) != edit.newText else { return nil }
            return Suggestion(label: item.label, text: edit.newText, range: range, kind: kind)
        }
    }

    func stop() {
        stopped = true
        if let process, process.isRunning { process.terminate() }
        events?.cancel()
        server = nil
        process = nil
    }
}
