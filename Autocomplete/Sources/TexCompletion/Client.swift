import Foundation
import LanguageClient
import LanguageServerProtocol
import JSONRPC
import ProcessEnv

struct Suggestion: Sendable {
    let label: String
    let text: String
    let range: NSRange
    let isCommand: Bool
}

// One lazily started server per open source editor. The controller serializes
// requests so a didChange can never overtake didOpen or another completion.
actor Client {
    private let executable: URL
    private let file: URL
    private var process: Process?
    private var server: InitializingServer?
    private var events: Task<Void, Never>?
    private var version = 0
    private var stopped = false

    init(executable: URL, file: URL?) {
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
        // Drain diagnostic notifications even though this feature only displays completions.
        events?.cancel()
        let stream = server.eventSequence
        events = Task { for await _ in stream {} }
        self.server = server
        version = 0
        return server
    }

    func suggestions(text: String, caret: Int) async throws -> [Suggestion] {
        guard !stopped, !Task.isCancelled, caret >= 0, caret <= text.utf16.count else { return [] }
        let server = try start()
        let uri = file.absoluteString
        // TexLab needs a token boundary after an unfinished command at EOF.
        let source = text.hasSuffix("\n") ? text : text + "\n"
        version += 1
        if version == 1 {
            let item = TextDocumentItem(uri: uri, languageId: .latex, version: version, text: source)
            try await server.textDocumentDidOpen(.init(textDocument: item))
        } else {
            let change = TextDocumentContentChangeEvent(range: nil, rangeLength: nil, text: source)
            try await server.textDocumentDidChange(.init(uri: uri, version: version, contentChange: change))
        }
        try Task.checkCancellation()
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
            // Exact command matches still insert braces or move into an existing argument.
            let isCommand = range.location > 0 &&
                string.substring(with: NSRange(location: range.location - 1, length: 1)) == "\\"
            guard isCommand || string.substring(with: range) != edit.newText else { return nil }
            return Suggestion(label: item.label, text: edit.newText, range: range, isCommand: isCommand)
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
