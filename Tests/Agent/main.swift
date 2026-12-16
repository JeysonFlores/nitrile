import AppKit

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
    let store = ConversationStore(directory: root.appendingPathComponent("display-cache"))
    func model(timeout: Duration = .seconds(10)) -> ChatModel {
        ChatModel(store: store, inactivityTimeout: timeout) {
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
    precondition(other.messages.count == 9)
    let cleared = try await store.load(root, provider: .claude)
    precondition(cleared.id == nil)
    print("Legacy config, provider isolation and New Chat passed")
}
do { try await test() } catch { print(error.localizedDescription); exit(1) }
