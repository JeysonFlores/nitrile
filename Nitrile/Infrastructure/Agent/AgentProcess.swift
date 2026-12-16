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

    init(provider: AgentProvider, root: URL, session: String?, executableURL: URL? = nil,
         skills: SkillLoader = .bundled) throws {
        wire = try AgentProtocol(provider: provider, root: root, session: session,
                                 instructions: skills.instructions(for: "nitrile-chat"))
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

        let stdout = AgentPipe(output.fileHandleForReading)
        let stderr = AgentPipe(errors.fileHandleForReading)
        let diagnostics = Task.detached { () -> String in
            var tail = Data()
            for await data in stderr.chunks {
                tail.append(data)
                tail = tail.suffix(1024)
            }
            return String(decoding: tail, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        reader = Task { [weak self, continuation = pipe.continuation] in
            defer {
                stdout.close()
                stderr.close()
                diagnostics.cancel()
            }
            do {
                // A pipe read may contain multiple frames or only part of a UTF-8 character.
                var pending = Data()
                for await chunk in stdout.chunks {
                    guard let self, !Task.isCancelled else { return }
                    var start = chunk.startIndex
                    for end in chunk.indices where chunk[end] == 10 {
                        pending.append(chunk[start..<end])
                        try self.receive(pending)
                        pending.removeAll(keepingCapacity: true)
                        start = end + 1
                    }
                    pending.append(chunk[start...])
                }
                if !pending.isEmpty { try self?.receive(pending) }
                let reason = await diagnostics.value
                throw AgentError(reason.isEmpty ? String(localized: "CLI exited. Check installation and sign-in.") : reason)
            } catch { continuation.finish(throwing: error) }
        }
    }

    private func receive(_ line: Data) throws {
        // Some launchers print a banner before the first protocol frame.
        guard line.first(where: { $0 > 32 }) == 123,
              let object = try JSONSerialization.jsonObject(with: line) as? AgentJSON else { return }
        try wire.receive(object, send: { self.write($0) }, emit: { self.pipe.continuation.yield($0) })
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

// FileHandle.bytes can serialize unrelated blocking reads, including TexLab's idle
// pipe. Dispatch only when this descriptor has data or reaches EOF.
private final class AgentPipe: @unchecked Sendable {
    private let source: DispatchSourceRead
    let chunks: AsyncStream<Data>

    init(_ handle: FileHandle) {
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        chunks = stream
        source = DispatchSource.makeReadSource(fileDescriptor: handle.fileDescriptor,
                                               queue: DispatchQueue(label: "Nitrile.agent.read"))
        source.setEventHandler { [weak self] in
            let data = handle.availableData
            if data.isEmpty {
                self?.close()
            } else {
                continuation.yield(data)
            }
        }
        source.setCancelHandler {
            try? handle.close()
            continuation.finish()
        }
        source.activate()
    }

    func close() { source.cancel() }
    deinit { close() }
}
