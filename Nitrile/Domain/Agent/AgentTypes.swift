import Foundation

enum AgentProvider: String, CaseIterable, Codable {
    case codex, claude, gemini

    var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .gemini: "Gemini"
        }
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    let assistant: Bool
    var text: String
    var attached = false
}

struct AgentError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum AgentEvent {
    case session(String)
    case messageBoundary
    case delta(String)
    case activity(String)
    case permission(String)
    case complete
}
