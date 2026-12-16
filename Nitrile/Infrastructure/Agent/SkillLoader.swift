import Foundation

struct SkillLoader {
    static let bundled = SkillLoader(resources: Bundle.main.resourceURL)
    let resources: URL?

    // Read only packaged skills. A project must never supply developer instructions.
    func instructions(for name: String) throws -> String {
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
              let file = resources?.appending(path: "skills/\(name)/SKILL.md"),
              let markdown = try? String(contentsOf: file, encoding: .utf8) else {
            throw AgentError(String(localized: "Could not load the bundled skill “\(name)”."))
        }

        // YAML is for skill discovery. Pass only the Markdown body to the CLI.
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else {
            throw AgentError(String(localized: "Invalid header in the bundled skill “\(name)”."))
        }
        let body = lines.dropFirst(end + 1).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else {
            throw AgentError(String(localized: "The bundled skill “\(name)” has no instructions."))
        }
        return body
    }
}
