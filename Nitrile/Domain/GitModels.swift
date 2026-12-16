import Foundation

struct GitCommit: Identifiable, Hashable {
    let id: String
    let date: Date
    let subject: String
    var shortID: String { String(id.prefix(7)) }
}

struct GitBranch: Identifiable, Hashable {
    let id: String
    let name: String
    let tip: String
}

struct GitOverview {
    let branches: [GitBranch]
    let current: String?
    let changes: Int
}

struct GitEntry: Identifiable, Hashable {
    let id: String
    let object: String
    let kind: String
    var directory: Bool { kind == "tree" }
    var name: String { String(id.split(separator: "/").last ?? "") }
}

struct GitTree {
    var children: [String: [GitEntry]] = [:]

    func file(_ path: String) -> GitEntry? {
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        return children[parent]?.first { !$0.directory && $0.id == path }
    }
}
