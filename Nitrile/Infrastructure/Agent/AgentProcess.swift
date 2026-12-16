import Foundation

@MainActor
final class AgentProcess {
    private let process = Process()
    private let input = Pipe()
    private let writer = DispatchQueue(label: "Nitrile.agent.stdin")
    private let driver: AgentDriver
    private let pipe = AsyncThrowingStream<AgentEvent, Error>.makeStream()
    var events: AsyncThrowingStream<AgentEvent, Error> { pipe.stream }
    private var reader: Task<Void, Never>?

    init(provider: AgentProvider, root: URL, session: String?, executableURL: URL? = nil,
         skills: SkillLoader = .bundled) throws {
        let wire = try AgentProtocol(provider: provider, root: root, session: session,
                                     instructions: skills.instructions(for: "nitrile-chat"))
        var env = ProcessInfo.processInfo.environment
        let path = AgentExecutable.searchPath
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
        driver = AgentDriver(wire: wire, handle: input.fileHandleForWriting, writer: writer, output: pipe.continuation)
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
        reader = Task.detached { [driver, continuation = pipe.continuation] in
            defer {
                stdout.close()
                stderr.close()
                diagnostics.cancel()
            }
            do {
                for await chunk in stdout.chunks {
                    try Task.checkCancellation()
                    try await driver.consume(chunk)
                }
                try await driver.finish()
                let reason = await diagnostics.value
                throw AgentError(reason.isEmpty ? String(localized: "CLI exited. Check installation and sign-in.") : reason)
            } catch { continuation.finish(throwing: error) }
        }
    }

    func send(_ prompt: String) { Task { [driver] in await driver.send(prompt) } }
    func answer(_ allow: Bool) { Task { [driver] in await driver.answer(allow) } }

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
final class AgentPipe: @unchecked Sendable {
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

enum AgentExecutable {
    static var searchPath: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return ["\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            + path.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
    }
}

// Keep JSON framing, protocol decoding and high-frequency deltas off the UI actor.
private actor AgentDriver {
    private var wire: AgentProtocol
    private let handle: FileHandle
    private let writer: DispatchQueue
    private let output: AsyncThrowingStream<AgentEvent, Error>.Continuation
    private var pending = Data()
    private var text = ""
    private var flushTask: Task<Void, Never>?

    init(wire: AgentProtocol, handle: FileHandle, writer: DispatchQueue,
         output: AsyncThrowingStream<AgentEvent, Error>.Continuation) {
        self.wire = wire
        self.handle = handle
        self.writer = writer
        self.output = output
    }

    func consume(_ chunk: Data) throws {
        var start = chunk.startIndex
        while let end = chunk[start...].firstIndex(of: 10) {
            pending.append(chunk[start..<end])
            try receive()
            start = end + 1
        }
        pending.append(chunk[start...])
    }

    private func receive() throws {
        defer { pending.removeAll(keepingCapacity: true) }
        // Some launchers print a banner before the first protocol frame.
        guard pending.first(where: { $0 > 32 }) == 123,
              let object = try JSONSerialization.jsonObject(with: pending) as? AgentJSON else { return }
        try wire.receive(object, send: write, emit: publish)
    }

    private func publish(_ event: AgentEvent) {
        if case .delta(let chunk) = event {
            text += chunk
            if flushTask == nil {
                flushTask = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    guard !Task.isCancelled else { return }
                    await self?.flush()
                }
            }
        } else {
            flush()
            output.yield(event)
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        if !text.isEmpty { output.yield(.delta(text)); text = "" }
    }

    func finish() throws {
        if !pending.isEmpty { try receive() }
        flush()
    }

    func send(_ prompt: String) { write(wire.start(prompt)) }

    func answer(_ allow: Bool) {
        if let response = wire.answer(allow) { write(response) }
    }

    private func write(_ object: AgentJSON) {
        writer.async { [handle, continuation = output] in
            do {
                var data = try JSONSerialization.data(withJSONObject: object)
                data.append(10)
                try handle.write(contentsOf: data)
            } catch { continuation.finish(throwing: error) }
        }
    }
}
