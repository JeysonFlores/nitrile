import Foundation

@MainActor
final class AgentProcess {
    private let process = Process()
    private let input = Pipe()
    private let writer = DispatchQueue(label: "Nitrile.agent.stdin")
    private var wire: AgentProtocol
    private let pipe = AsyncThrowingStream<AgentEvent, Error>.makeStream()
    var events: AsyncThrowingStream<AgentEvent, Error> { pipe.stream }
    private var reader: Task<Void, Never>?

    init(provider: AgentProvider, root: URL, session: String?, executableURL: URL? = nil) throws {
        wire = AgentProtocol(provider: provider, root: root, session: session)
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = ["\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin",
                    "/opt/homebrew/bin", "/usr/local/bin"] + (env["PATH"] ?? "/usr/bin:/bin")
            .split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        let candidates = path.map { $0 + "/" + provider.rawValue }
        guard let executable = executableURL?.path ?? candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw AgentError(String(localized: "Install \(provider.title) and sign in from Terminal first."))
        }
        if let session, session.isEmpty || session.count > 256 || session.hasPrefix("-") ||
            !session.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }) {
            throw AgentError(String(localized: "Invalid conversation ID. Start a new chat."))
        }
        env["PATH"] = path.joined(separator: ":")
        env.removeValue(forKey: "CLAUDECODE")
        process.environment = env
        process.executableURL = URL(fileURLWithPath: executable)
        process.currentDirectoryURL = root
        process.arguments = wire.arguments
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()

        let diagnostics = Task.detached { () -> String in
            var tail = Data()
            while let data = try? errors.fileHandleForReading.read(upToCount: 4096), !data.isEmpty {
                tail.append(data)
                tail = tail.suffix(1024)
            }
            return String(decoding: tail, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        reader = Task { [weak self, continuation = pipe.continuation] in
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard let self, !Task.isCancelled else { return }
                    // Some launchers print a banner before the first protocol frame.
                    guard line.trimmingCharacters(in: .whitespaces).hasPrefix("{"),
                          let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? AgentJSON else { continue }
                    try self.wire.receive(object, send: { self.write($0) }, emit: { continuation.yield($0) })
                }
                let reason = await diagnostics.value
                throw AgentError(reason.isEmpty ? String(localized: "CLI exited. Check installation and sign-in.") : reason)
            } catch { continuation.finish(throwing: error) }
        }
    }

    func send(_ prompt: String) { write(wire.start(prompt)) }

    func answer(_ allow: Bool) {
        if let response = wire.answer(allow) { write(response) }
    }

    private func write(_ object: AgentJSON) {
        writer.async { [handle = input.fileHandleForWriting, continuation = pipe.continuation] in
            do {
                var data = try JSONSerialization.data(withJSONObject: object)
                data.append(10)
                try handle.write(contentsOf: data)
            } catch { continuation.finish(throwing: error) }
        }
    }

    func close() {
        reader?.cancel()
        pipe.continuation.finish()
        if process.isRunning { process.terminate() }
        writer.async { [handle = input.fileHandleForWriting] in try? handle.close() }
    }

    deinit {
        reader?.cancel()
        if process.isRunning { process.terminate() }
    }
}
