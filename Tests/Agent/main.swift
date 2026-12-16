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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Nitrile")
    try Data(#"{"formulas":"abc","custom":{"a":{"latex":"x"}},"unknown":7}"#.utf8).write(to: file)
    let fixture = URL(fileURLWithPath: "Tests/Agent/fixture.py")
    let store = ConversationStore(directory: root.appendingPathComponent("display-cache"))
    func model() -> ChatModel {
        ChatModel(store: store) {
            try AgentProcess(provider: $0, root: $1, session: $2, executableURL: fixture)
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
            precondition(chat.messages.last?.text == "Hello 🌎")
        }
        chat.draft = "pause"
        chat.send()
        chat.stop()
        precondition(!chat.busy && chat.draft == "pause")
        let reopened = model()
        reopened.open(root)
        try await wait(reopened) { reopened.ready }
        precondition(reopened.provider == provider && reopened.messages.count == 4)
        reopened.draft = "resume me"
        reopened.send()
        try await wait(reopened) { reopened.permission != nil }
        reopened.answer(false)
        try await wait(reopened) { !reopened.busy }
        precondition(reopened.messages.count == 6)
        reopened.stop()
        print(provider.title, "streaming, permissions, cancellation and resume passed")
    }
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! AgentJSON
    precondition(json["unknown"] as? Int == 7 && json["formulas"] as? String == "abc")
    let agent = json["agent"] as! [String: [String: String]]
    for provider in AgentProvider.allCases {
        precondition(agent[provider.rawValue] == ["conversation_id": "test-" + provider.rawValue])
    }
    try await store.link(root, provider: .claude, previous: "test-claude", id: nil)
    let other = try await store.load(root, provider: .codex)
    precondition(other.messages.count == 6)
    let cleared = try await store.load(root, provider: .claude)
    precondition(cleared.id == nil)
    print("Legacy config, provider isolation and New Chat passed")
}
do { try await test() } catch { print(error.localizedDescription); exit(1) }
