import Foundation

struct ProjectConfig: Codable {
    struct Custom: Codable {
        let name: [String: String]
        let latex: String
        let preview: String?
    }

    struct AgentSession: Codable {
        let conversationID: String?

        enum CodingKeys: String, CodingKey {
            case conversationID = "conversation_id"
        }
    }

    let agent: [String: AgentSession]?
    let formulas: String
    let custom: [String: Custom]

    static var all: [Formula] { Builtins.groups.flatMap(\.items) }

    init(selected: Set<String>) {
        formulas = Self.all.map(\.id).filter(selected.contains).joined(separator: "*")
        custom = [:]
        agent = [:]
    }

    var groups: [FormulaGroup] {
        let selected = Set(formulas.components(separatedBy: "*"))
        var result = Builtins.groups.compactMap { group -> FormulaGroup? in
            let items = group.items.filter { selected.contains($0.id) }
            return items.isEmpty ? nil : FormulaGroup(id: group.id, names: group.names, items: items)
        }
        if !custom.isEmpty {
            let items = custom.sorted { $0.key < $1.key }.map { symbol, item in
                Formula(id: symbol, symbol: symbol, names: item.name, preview: item.preview ?? item.latex,
                        code: item.latex, dependencies: [])
            }
            result.append(FormulaGroup(id: "custom", names: ["en": String(localized: "Custom")], items: items))
        }
        return result
    }

    var skeleton: String {
        var packages = Set<String>()
        var imports: [String] = []
        let dependencies = groups.flatMap(\.items).flatMap(\.dependencies)
        for dep in dependencies where packages.insert(dep.name).inserted {
            var seen = Set<String>()
            let options = dependencies.filter { $0.name == dep.name }.flatMap(\.options)
                .filter { seen.insert($0).inserted }
            let flags = options.isEmpty ? "" : "[" + options.joined(separator: ",") + "]"
            imports.append("\\usepackage\(flags){\(dep.name)}")
        }
        return (["\\documentclass{article}"] + imports + [
            "", "\\begin{document}", "\\null", "", "\\end{document}", ""
        ]).joined(separator: "\n")
    }
}
