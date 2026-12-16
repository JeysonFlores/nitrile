import Foundation

typealias AgentJSON = [String: Any]

// A single state machine per subprocess. Only one prompt may be outstanding.
struct AgentProtocol {
    let provider: AgentProvider
    let root: URL
    private let instructions: String
    var session: String?
    private var ready = false
    private var prompt = ""
    private var streamed = false
    private var messageID: String?
    private var permission: AgentJSON?
    private var firstTurn = true
    private var nextID = 3

    init(provider: AgentProvider, root: URL, session: String?, instructions: String) {
        self.instructions = instructions
        self.provider = provider
        self.root = root
        self.session = session
    }

    var arguments: [String] {
        switch provider {
        case .codex: return ["app-server"]
        case .gemini: return ["--acp"]
        case .claude:
            return ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                    "--verbose", "--include-partial-messages", "--permission-prompt-tool", "stdio",
                    "--append-system-prompt", instructions]
                + (session.map { ["--resume", $0] } ?? [])
        }
    }

    private func rpc(_ method: String, _ params: AgentJSON, id: Int? = nil) -> AgentJSON {
        var request: AgentJSON = ["method": method, "params": params]
        if provider == .gemini { request["jsonrpc"] = "2.0" }
        request["id"] = id
        return request
    }

    mutating func start(_ text: String) -> AgentJSON {
        messageID = nil
        prompt = text
        streamed = false
        if ready || provider == .claude { return turn() }
        let info = ["name": "nitrile", "version": "1.0"]
        if provider == .gemini {
            return rpc("initialize", ["protocolVersion": 1, "clientInfo": info, "clientCapabilities": AgentJSON()], id: 1)
        }
        return rpc("initialize", ["clientInfo": info], id: 1)
    }

    private mutating func turn() -> AgentJSON {
        defer { nextID += 1 }
        var content: [AgentJSON] = [["type": "text", "text": prompt]]
        switch provider {
        case .codex:
            content[0]["text_elements"] = [AgentJSON]()
            return rpc("turn/start", ["threadId": session ?? "", "input": content], id: nextID)
        case .gemini:
            // ACP fallback. Supply context on the first turn after session/new or session/load.
            if firstTurn {
                firstTurn = false
                content.insert(["type": "text", "text": instructions + "\n\n## User request\n\n"], at: 0)
            }
            return rpc("session/prompt", ["sessionId": session ?? "", "prompt": content], id: nextID)
        case .claude:
            return ["type": "user", "message": ["role": "user", "content": prompt]]
        }
    }

    private mutating func textDelta(_ text: String, id: String?, emit: (AgentEvent) -> Void) {
        if let id, id != messageID {
            messageID = id
            emit(.messageBoundary)
        }
        emit(.delta(text))
    }

    mutating func receive(_ json: AgentJSON, send: (AgentJSON) -> Void, emit: (AgentEvent) -> Void) throws {
        if provider == .claude {
            try claude(json, send: send, emit: emit)
            return
        }
        if let error = json["error"] as? AgentJSON {
            throw AgentError(error["message"] as? String ?? String(localized: "CLI request failed."))
        }
        let params = json["params"] as? AgentJSON ?? [:]
        if let method = json["method"] as? String {
            if let id = json["id"] {
                switch method {
                case "item/commandExecution/requestApproval", "item/fileChange/requestApproval", "session/request_permission":
                    guard permission == nil else {
                        send(approval(json, allow: false))
                        return
                    }
                    permission = json
                    let tool = params["toolCall"] as? AgentJSON
                    let title = params["command"] as? String ?? tool?["title"] as? String ?? params["reason"] as? String
                    emit(.permission(title ?? String(localized: "Allow project file changes?")))
                default:
                    send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Unsupported request"]])
                }
                return
            }
            guard ready else { return } // Ignore ACP replay during session/load.
            switch method {
            case "item/agentMessage/delta":
                if let text = params["delta"] as? String {
                    textDelta(text, id: params["itemId"] as? String, emit: emit)
                }
            case "item/started":
                if let item = params["item"] as? AgentJSON, let type = item["type"] as? String {
                    if type == "agentMessage" {
                        messageID = item["id"] as? String
                        emit(.messageBoundary)
                    }
                    emit(.activity(item["command"] as? String ?? type))
                }
            case "turn/completed":
                let turn = params["turn"] as? AgentJSON
                if turn?["status"] as? String != "completed" {
                    let error = turn?["error"] as? AgentJSON
                    throw AgentError(error?["message"] as? String ?? String(localized: "Codex stopped the turn."))
                }
                emit(.complete)
            case "session/update":
                guard let update = params["update"] as? AgentJSON else { return }
                let kind = update["sessionUpdate"] as? String
                if kind == "agent_message_chunk" {
                    if let content = update["content"] as? AgentJSON, let text = content["text"] as? String {
                        textDelta(text, id: update["messageId"] as? String, emit: emit)
                    }
                } else {
                    if kind == "agent_thought_chunk" || kind == "tool_call" { emit(.messageBoundary) }
                    if let title = update["title"] as? String { emit(.activity(title)) }
                }
            default: break
            }
            return
        }
        guard let id = json["id"] as? Int else { return }
        let result = json["result"] as? AgentJSON ?? [:]
        if id == 1 {
            var options: AgentJSON = ["cwd": root.path]
            if provider == .codex {
                send(rpc("initialized", [:]))
                options["developerInstructions"] = instructions
                options["approvalPolicy"] = "on-request"
                options["sandbox"] = "workspace-write"
                options["threadId"] = session
                if session != nil { options["excludeTurns"] = true }
                send(rpc(session == nil ? "thread/start" : "thread/resume", options, id: 2))
            } else {
                let capabilities = result["agentCapabilities"] as? AgentJSON
                if session != nil && capabilities?["loadSession"] as? Bool != true {
                    throw AgentError(String(localized: "This Gemini CLI cannot resume sessions. Update it or start a new chat."))
                }
                options["mcpServers"] = [AgentJSON]()
                options["sessionId"] = session
                send(rpc(session == nil ? "session/new" : "session/load", options, id: 2))
            }
        } else if id == 2 {
            let thread = result["thread"] as? AgentJSON
            guard let identifier = thread?["id"] as? String ?? result["sessionId"] as? String ?? session,
                  !identifier.isEmpty else { throw AgentError(String(localized: "Missing conversation ID.")) }
            session = identifier
            ready = true
            emit(.session(identifier))
            send(turn())
        } else if provider == .gemini && id == nextID - 1 { emit(.complete) }
    }

    private mutating func claude(_ json: AgentJSON, send: (AgentJSON) -> Void, emit: (AgentEvent) -> Void) throws {
        switch json["type"] as? String {
        case "system":
            if json["subtype"] as? String == "init", let id = json["session_id"] as? String {
                session = id
                emit(.session(id))
            }
        case "control_request":
            guard let request = json["request"] as? AgentJSON, request["subtype"] as? String == "can_use_tool",
                  permission == nil else { send(approval(json, allow: false)); return }
            permission = json
            let input = request["input"] as? AgentJSON
            let target = input?["command"] as? String ?? input?["file_path"] as? String ?? ""
            emit(.permission((request["tool_name"] as? String ?? "Claude") + " " + target))
        case "stream_event":
            guard let event = json["event"] as? AgentJSON else { return }
            if event["type"] as? String == "message_start" {
                streamed = false
                emit(.messageBoundary)
            }
            if event["type"] as? String == "content_block_start",
               let block = event["content_block"] as? AgentJSON, block["type"] as? String == "text" {
                emit(.messageBoundary)
            }
            if let delta = event["delta"] as? AgentJSON, let text = delta["text"] as? String {
                streamed = true
                emit(.delta(text))
            }
            if let block = event["content_block"] as? AgentJSON, let name = block["name"] as? String {
                emit(.activity(name))
            }
        case "assistant":
            let message = json["message"] as? AgentJSON
            if !streamed, let blocks = message?["content"] as? [AgentJSON] {
                for block in blocks {
                    if let text = block["text"] as? String { emit(.delta(text)); streamed = true }
                }
            }
        case "result":
            let result = json["result"] as? String
            if json["is_error"] as? Bool == true {
                throw AgentError(result ?? String(localized: "Claude could not complete the request."))
            }
            if !streamed, let result { emit(.delta(result)) }
            emit(.complete)
        default: break
        }
    }

    mutating func answer(_ allow: Bool) -> AgentJSON? {
        guard let request = permission else { return nil }
        permission = nil
        return approval(request, allow: allow)
    }

    private func approval(_ request: AgentJSON, allow: Bool) -> AgentJSON {
        let id = request["id"] ?? NSNull()
        switch provider {
        case .codex: return ["id": id, "result": ["decision": allow ? "accept" : "decline"]]
        case .claude:
            let tool = request["request"] as? AgentJSON
            let response: AgentJSON = allow ? ["behavior": "allow", "updatedInput": tool?["input"] ?? AgentJSON()]
                : ["behavior": "deny", "message": "Denied"]
            let reply: AgentJSON = ["subtype": "success", "request_id": request["request_id"] ?? "", "response": response]
            return ["type": "control_response", "response": reply]
        case .gemini:
            let params = request["params"] as? AgentJSON
            let options = params?["options"] as? [AgentJSON]
            var outcome = ["outcome": "cancelled"]
            if allow, let option = options?.first(where: { $0["kind"] as? String == "allow_once" }),
               let choice = option["optionId"] as? String {
                outcome = ["outcome": "selected", "optionId": choice]
            }
            return ["jsonrpc": "2.0", "id": id, "result": ["outcome": outcome]]
        }
    }
}
