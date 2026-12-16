import AppKit
import CryptoKit

@MainActor func wait(_ chat: ChatModel, until done: () -> Bool) async throws {
    for _ in 0..<500 {
        if let failure = chat.failure { throw AgentError(failure) }
        if done() { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    throw AgentError("Timed out waiting for CLI")
}

@MainActor func test() async throws {
    // Simulate the independent, idle FileHandle.bytes reader used by autocomplete.
    let idle = Pipe()
    let pending = Task.detached {
        for try await _ in idle.fileHandleForReading.bytes.lines {}
    }
    defer { idle.fileHandleForWriting.closeFile(); pending.cancel() }
    try await Task.sleep(for: .milliseconds(150))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Nitrile")
    try Data(#"{"formulas":"abc","custom":{"a":{"latex":"x"}},"unknown":7}"#.utf8).write(to: file)
    let fixture = URL(fileURLWithPath: "Tests/Agent/fixture.py")
    let resources = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "StaticData")
    let skills = SkillLoader(resources: resources)
    let instructions = try skills.instructions(for: "nitrile-chat")
    precondition(!instructions.isEmpty && !instructions.hasPrefix("---"))
    precondition((try? skills.instructions(for: "../nitrile-chat")) == nil)
    let broken = SkillLoader(resources: root)
    precondition((try? broken.instructions(for: "nitrile-chat")) == nil)
    let shadow = root.appending(path: "skills/nitrile-chat/SKILL.md")
    try FileManager.default.createDirectory(at: shadow.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("invalid header".utf8).write(to: shadow)
    precondition((try? broken.instructions(for: "nitrile-chat")) == nil)
    try Data("---\nname: nitrile-chat\n---\n".utf8).write(to: shadow)
    precondition((try? broken.instructions(for: "nitrile-chat")) == nil)
    try Data("---\nname: nitrile-chat\n---\nproject override".utf8).write(to: shadow)
    let store = ConversationStore(legacyDirectory: root.appendingPathComponent("display-cache"))
    func model(timeout: Duration = .seconds(10)) -> ChatModel {
        ChatModel(store: store, codex: nil, inactivityTimeout: timeout) {
            try AgentProcess(provider: $0, root: $1, session: $2, executableURL: fixture, skills: skills)
        }
    }
    for provider in AgentProvider.allCases {
        let chat = model()
        chat.open(root, provider: provider)
        try await wait(chat) { chat.ready }
        precondition(chat.messages.isEmpty)
        for message in ["first", "second"] {
            chat.draft = message
            chat.attachment = "unsaved"
            chat.send()
            try await wait(chat) { chat.permission != nil }
            chat.answer(false)
            try await wait(chat) { !chat.busy }
            precondition(chat.messages.suffix(3).map(\.text) == [message, "I’ll check.", "Hello 🌎"])
            precondition(chat.messages.suffix(3).map(\.assistant) == [false, true, true])
        }
        chat.draft = "pause"
        chat.send()
        chat.stop()
        precondition(!chat.busy && chat.draft == "pause")
        let reopened = model()
        reopened.open(root)
        try await wait(reopened) { reopened.ready }
        precondition(reopened.provider == provider && reopened.messages.count == 6)
        precondition(reopened.messages.filter { !$0.assistant }.map(\.text) == ["first", "second"])
        precondition(reopened.messages.map(\.id) == chat.messages.map(\.id))
        reopened.draft = "resume me"
        reopened.send()
        try await wait(reopened) { reopened.permission != nil }
        reopened.answer(false)
        try await wait(reopened) { !reopened.busy }
        precondition(reopened.messages.count == 9)
        precondition(reopened.messages.suffix(3).map(\.text) == ["resume me", "I’ll check.", "Hello 🌎"])
        reopened.stop()
        print(provider.title, "skill injection, separate streamed bubbles, permissions, cancellation and resume passed")
    }
    let burst = try AgentProcess(provider: .codex, root: root, session: nil, executableURL: fixture, skills: skills)
    burst.send("burst")
    var deltas = 0
    var bubbles = [String]()
    var boundary = true
    for try await event in burst.events {
        if case .complete = event { break }
        if case .messageBoundary = event { boundary = true }
        if case .delta(let text) = event {
            deltas += 1
            if boundary { bubbles.append(""); boundary = false }
            bubbles[bubbles.count - 1] += text
        }
    }
    burst.close()
    precondition(bubbles == [String(repeating: "x", count: 1000), "done"] && deltas < 100)
    print("1,001 text fragments delivered in", deltas, "updates with both messages intact")

    let stalled = model(timeout: .seconds(1))
    stalled.open(root, provider: .codex)
    try await wait(stalled) { stalled.ready }
    stalled.draft = "pause"
    stalled.attachment = "recover this"
    stalled.send()
    try await Task.sleep(for: .milliseconds(1400))
    precondition(!stalled.busy && stalled.failure?.contains("Codex") == true)
    precondition(stalled.draft == "pause" && stalled.attachment == "recover this")
    precondition(stalled.messages.count == 9)
    print("Idle pipe isolation and silent CLI draft recovery passed")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! AgentJSON
    precondition(json["unknown"] as? Int == 7 && json["formulas"] as? String == "abc")
    let agent = json["agent"] as! [String: [String: String]]
    for provider in AgentProvider.allCases {
        precondition(agent[provider.rawValue] == ["conversation_id": "test-" + provider.rawValue])
    }
    try await store.link(root, provider: .claude, previous: "test-claude", id: nil)
    let other = try await store.load(root, provider: .codex)
    precondition(other.page.messages.count == 9)
    let cleared = try await store.load(root, provider: .claude)
    precondition(cleared.id == nil)
    print("Legacy config, provider isolation and New Chat passed")
    try await historyChecks(root: root, store: store)
    try await projectCacheChecks(root: root, store: store)
}

@MainActor func historyChecks(root: URL, store: ConversationStore) async throws {
    let fixture = root.appendingPathComponent("history.py")
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "Tests/Agent/history.py"), to: fixture)
    let history = CodexHistory(executable: fixture)
    let chat = ChatModel(store: store, codex: history)
    chat.open(root, provider: .codex)
    try await wait(chat) { chat.ready && !chat.syncing }
    precondition(chat.messages.map(\.text) == ["Test", "Checking…", "Done", "Another", "Reply"])
    precondition(chat.messages[0].attached)
    let ids = chat.messages.map(\.id)
    chat.reload()
    try await wait(chat) { chat.ready && !chat.syncing }
    precondition(chat.messages.map(\.id) == ids)

    let broken = "interrupted"
    let database = try store.databaseURL(root)
    try await store.append(root, provider: .codex, id: broken, messages: chat.messages)
    do {
        _ = try await history.synchronize(root: root, id: broken, database: database)
        preconditionFailure("Incomplete sync succeeded")
    } catch {}
    let intact = try await store.page(root, provider: .codex, id: broken)
    precondition(intact.messages.map(\.id) == ids)
    print("Paged Codex history, attachment filtering, bubble boundaries and interrupted sync passed")

    let id = "gemini-legacy"
    try await store.link(root, provider: .gemini, previous: "test-gemini", id: id)
    let legacy = try oldCache(root, .gemini, id, "json")
    let rows = (0..<10000).map { ChatMessage(assistant: $0 % 2 == 1, text: String($0)) }
    try JSONEncoder().encode(rows).write(to: legacy)
    let migrated = try await store.page(root, provider: .gemini, id: id)
    precondition(migrated.total == 10000 && migrated.messages == Array(rows.suffix(30)))
    precondition(!FileManager.default.fileExists(atPath: legacy.path))
    let clock = ContinuousClock()
    let time = try await clock.measure {
        let cached = try await store.load(root, provider: .gemini)
        precondition(cached.page.messages.count == 30)
    }
    print("10,000-message warm cache, latest 30 loaded in", time)
    chat.open(root, provider: .gemini)
    try await wait(chat) { chat.ready }
    var seen = Set(chat.messages.map(\.id))
    while chat.hasOlder {
        let anchor = chat.messages.first!.id
        await chat.load(.older)
        precondition(chat.messages.count <= 150 && chat.messages.contains { $0.id == anchor })
        for message in chat.messages { seen.insert(message.id) }
    }
    precondition(seen.count == rows.count && chat.messages.first?.text == "0")
    while chat.hasNewer {
        let anchor = chat.messages.last!.id
        await chat.load(.newer)
        precondition(chat.messages.count <= 150 && chat.messages.contains { $0.id == anchor })
    }
    precondition(chat.messages == Array(rows.suffix(150)))
    await chat.load(.older)
    await chat.load(.latest)
    precondition(chat.messages == Array(rows.suffix(30)))
    print("Legacy migration, full bidirectional paging and bounded window passed")
}

private func oldCache(_ root: URL, _ provider: AgentProvider, _ id: String, _ ext: String) throws -> URL {
    let directory = root.appendingPathComponent("display-cache")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let identity = [root.standardizedFileURL.path, provider.rawValue, id].joined(separator: "\u{0}")
    let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent(digest + "." + ext)
}

private func projectCacheChecks(root: URL, store: ConversationStore) async throws {
    let manager = FileManager.default
    let database = try store.databaseURL(root)
    precondition(database.standardizedFileURL.path == root.appending(path: ".nitrile/cache.db").resolvingSymlinksInPath().path)
    let id = "same-'id"
    let row = ChatMessage(assistant: true, text: "Imported SQLite")
    let old = try oldCache(root, .claude, id, "sqlite")
    let blob = try JSONEncoder().encode(row).map { String(format: "%02x", $0) }.joined()
    let sql = Process()
    sql.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    sql.arguments = [old.path, """
        CREATE TABLE messages(position INTEGER PRIMARY KEY, body BLOB NOT NULL);
        CREATE TABLE sync(updated INTEGER NOT NULL);
        INSERT INTO messages VALUES (1, X'\(blob)');
        """]
    try sql.run()
    sql.waitUntilExit()
    precondition(sql.terminationStatus == 0)
    let imported = try await store.page(root, provider: .claude, id: id)
    precondition(imported.messages == [row] && !manager.fileExists(atPath: old.path))
    let sync = try TranscriptDatabase(database, provider: .codex, id: id)
    let started = try sync.beginSync(updated: 321)
    precondition(started)
    let reply = ChatMessage(assistant: true, text: "Codex")
    try sync.stage([reply])
    try await store.append(root, provider: .claude, id: id, messages: [reply])
    let committed = try sync.finishSync(updated: 321)
    precondition(committed)
    let left = try await store.page(root, provider: .claude, id: id)
    let right = try await store.page(root, provider: .codex, id: id)
    precondition(left.messages == [row, reply] && right.messages == [reply])
    let second = root.appendingPathComponent("Other")
    try manager.createDirectory(at: second, withIntermediateDirectories: false)
    let hidden = second.appendingPathComponent(".nitrile")
    try manager.createDirectory(at: hidden, withIntermediateDirectories: false)
    let rules = hidden.appendingPathComponent(".gitignore")
    try Data("existing-rule".utf8).write(to: rules)
    let empty = try await store.page(second, provider: .codex, id: id)
    let preserved = try String(contentsOf: rules, encoding: .utf8)
    precondition(preserved.hasPrefix("existing-rule\n") && preserved.contains("/cache.db\n"))
    let git = Process()
    git.currentDirectoryURL = second
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["init", "-q"]
    try git.run()
    git.waitUntilExit()
    let check = Process()
    check.currentDirectoryURL = second
    check.executableURL = git.executableURL
    check.arguments = ["check-ignore", ".nitrile/cache.db", ".nitrile/cache.db-journal", ".nitrile/cache.db-wal"]
    let output = Pipe()
    check.standardOutput = output
    try check.run()
    check.waitUntilExit()
    let ignored = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    precondition(ignored.split(separator: "\n").count == 3)
    precondition(empty.messages.isEmpty)
    let copy = root.appendingPathComponent("Moved")
    try manager.createDirectory(at: copy, withIntermediateDirectories: false)
    try manager.copyItem(at: database.deletingLastPathComponent(), to: copy.appendingPathComponent(".nitrile"))
    let moved = try await store.page(copy, provider: .claude, id: id)
    precondition(moved.messages == [row, reply])
    print("Project-local SQLite, legacy database import, cross-provider sync and project isolation passed")
}

do { try await test() } catch { print(error.localizedDescription); exit(1) }
