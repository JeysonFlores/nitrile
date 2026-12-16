import Foundation
import CryptoKit

// This connection only reads history. Never resume a project thread, start a
// model turn, or run the CLI inside a project during background restoration.
struct CodexHistory: Sendable {
    var executable: URL?
    private enum Failure: Error { case unavailable, invalidResponse }

    func synchronize(root: URL, id: String, database: URL,
                     preview: @Sendable ([ChatMessage]) async -> Void = { _ in }) async throws -> Bool {
        guard !id.isEmpty, id.count <= 256, id.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) })
        else { throw Failure.invalidResponse }
        let paths = AgentExecutable.searchPath
        guard let command = executable?.path ?? paths.map({ $0 + "/codex" }).first(where: FileManager.default.isExecutableFile)
        else { throw Failure.unavailable }

        let server = Process()
        server.executableURL = URL(fileURLWithPath: command)
        server.arguments = ["app-server"]
        server.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = paths.joined(separator: ":")
        server.environment = environment
        let input = Pipe(), output = Pipe()
        server.standardInput = input
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        try Task.checkCancellation()
        try server.run()
        let reader = AgentPipe(output.fileHandleForReading)
        var chunks = reader.chunks.makeAsyncIterator()
        defer {
            reader.close()
            try? writer.close()
            if server.isRunning { server.terminate() }
        }

        func send(_ method: String, _ params: AgentJSON, _ number: Int?) throws {
            var packet: AgentJSON = ["method": method, "params": params]
            packet["id"] = number
            var data = try JSONSerialization.data(withJSONObject: packet)
            data.append(10)
            try writer.write(contentsOf: data)
        }

        var pending = Data()
        var sequence = 0
        func request(_ method: String, _ params: AgentJSON) async throws -> AgentJSON {
            try Task.checkCancellation()
            sequence += 1
            let timeout = Task {
                try await Task.sleep(for: .seconds(20))
                reader.close()
            }
            defer { timeout.cancel() }
            try send(method, params, sequence)
            while let chunk = await chunks.next() {
                try Task.checkCancellation()
                var start = chunk.startIndex
                while let end = chunk[start...].firstIndex(of: 10) {
                    pending.append(chunk[start..<end])
                    start = end + 1
                    defer { pending.removeAll(keepingCapacity: true) }
                    guard let packet = try? JSONSerialization.jsonObject(with: pending) as? AgentJSON,
                          packet["id"] as? Int == sequence else { continue }
                    guard let result = packet["result"] as? AgentJSON else { throw Failure.invalidResponse }
                    return result
                }
                pending.append(chunk[start...])
            }
            throw Failure.unavailable
        }

        _ = try await request("initialize", ["clientInfo": ["name": "nitrile", "version": "1.0"]])
        try send("initialized", [:], nil)
        let meta = try await request("thread/read", ["threadId": id, "includeTurns": false])
        guard let thread = meta["thread"] as? AgentJSON, thread["id"] as? String == id,
              let cwd = thread["cwd"] as? String, cwd.hasPrefix("/"),
              URL(fileURLWithPath: cwd).resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path
        else { throw Failure.invalidResponse }

        let db = try TranscriptDatabase(database, provider: .codex, id: id)
        let updated = thread["updatedAt"] as? Int ?? 0
        guard try db.beginSync(updated: updated) else { return false }
        var cursor: String?
        repeat {
            var params: AgentJSON = ["threadId": id, "limit": 15, "sortDirection": "desc", "itemsView": "full"]
            params["cursor"] = cursor
            let response = try await request("thread/turns/list", params)
            guard let turns = response["data"] as? [AgentJSON] else { throw Failure.invalidResponse }
            // Stage newest first. On a cold start the sidebar can show recent
            // replies while older pages are still arriving.
            var batch = [ChatMessage]()
            for turn in turns {
                try Task.checkCancellation()
                batch.append(contentsOf: try Self.messages(turn).reversed())
            }
            if cursor == nil { await preview(Array(batch.prefix(TranscriptPage.size).reversed())) }
            try db.stage(batch)
            let next = response["nextCursor"] as? String
            if let next, next == cursor || turns.isEmpty { throw Failure.invalidResponse }
            cursor = next
        } while cursor != nil
        return try db.finishSync(updated: updated)
    }

    static func messages(_ turn: AgentJSON) throws -> [ChatMessage] {
        guard let turnID = turn["id"] as? String, let items = turn["items"] as? [AgentJSON],
              turn["status"] as? String != "inProgress" else { throw Failure.invalidResponse }
        return try items.compactMap { item in
            let type = item["type"] as? String
            let assistant = type == "agentMessage"
            guard assistant || type == "userMessage" else { return nil }
            guard let itemID = item["id"] as? String else { throw Failure.invalidResponse }
            var text: String
            var attached = false
            if assistant {
                text = item["text"] as? String ?? ""
            } else {
                let content = item["content"] as? [AgentJSON] ?? []
                text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if let marker = text.range(of: "\n\nAttached editor source:\n") {
                    attached = true
                    text = String(text[..<marker.lowerBound])
                }
            }
            guard !text.isEmpty else { return nil }
            let seconds = (item["startedAtMs"] as? Double).map { $0 / 1000 }
                ?? (turn["startedAt"] as? Double) ?? 0
            let digest = SHA256.hash(data: Data("\(turnID)/\(itemID)".utf8))
            let uuid = digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
            return ChatMessage(id: uuid, date: Date(timeIntervalSince1970: seconds), assistant: assistant,
                               text: text, attached: attached)
        }
    }
}
