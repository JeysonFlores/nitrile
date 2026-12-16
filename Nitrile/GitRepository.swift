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

struct GitRepository {
    let root: URL

    enum Failure: LocalizedError {
        case command, large, unreadable
        var errorDescription: String? {
            switch self {
            case .command: String(localized: "Git could not read this version. Refresh the history and try again.")
            case .large: String(localized: "This file is too large to preview.")
            case .unreadable: String(localized: "This file cannot be displayed as text.")
            }
        }
    }

    // Run off the main actor. Drain stdout before waiting, including for large trees.
    private func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false",
                             "-c", "color.ui=false", "-C", root.path] + arguments
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_NO_LAZY_FETCH"] = "1"
        process.environment = env
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.command }
        return data
    }

    private func text(_ arguments: [String]) throws -> String {
        String(decoding: try run(arguments), as: UTF8.self)
    }

    func overview() throws -> GitOverview? {
        guard (try? text(["rev-parse", "--is-inside-work-tree"])) == "true\n" else { return nil }
        let head = try? text(["symbolic-ref", "-q", "HEAD"]).trimmingCharacters(in: .newlines)
        let refs = try text(["for-each-ref", "--format=%(refname)%00%(objectname)%00%(symref)",
                             "refs/heads", "refs/remotes"])
        var branches = refs.split(separator: "\n").compactMap { row -> GitBranch? in
            let fields = row.split(separator: "\0", omittingEmptySubsequences: false)
            guard fields.count == 3, fields[2].isEmpty else { return nil }
            let ref = String(fields[0])
            let name = ref.split(separator: "/").dropFirst(2).joined(separator: "/")
            return GitBranch(id: ref, name: name, tip: String(fields[1]))
        }
        if head == nil, let tip = try? text(["rev-parse", "--verify", "HEAD"]) {
            branches.insert(GitBranch(id: "HEAD", name: "HEAD", tip: tip.trimmingCharacters(in: .newlines)), at: 0)
        }
        let status = try run(["status", "--porcelain=v1", "-z", "--no-renames", "-uall", "--", "."])
        return GitOverview(branches: branches, current: head ?? "HEAD", changes: status.count { $0 == 0 })
    }

    func commits(_ branch: GitBranch, limit: Int, search: String = "") throws -> [GitCommit] {
        var args = ["log", "-z", "--no-show-signature", "--format=%H%x00%ct%x00%s"]
        if search.isEmpty { args.append("--max-count=\(limit)") }
        let fields = try text(args + [branch.tip, "--"]).split(separator: "\0", omittingEmptySubsequences: false)
        var result: [GitCommit] = []
        for i in stride(from: 0, to: fields.count - 2, by: 3) {
            let id = String(fields[i]), title = String(fields[i + 2])
            guard search.isEmpty || title.localizedCaseInsensitiveContains(search) ||
                    id.localizedCaseInsensitiveContains(search) else { continue }
            result.append(GitCommit(id: id, date: Date(timeIntervalSince1970: Double(fields[i + 1]) ?? 0),
                                    subject: title))
            if result.count == limit { break }
        }
        return result
    }

    func tree(_ commit: GitCommit) throws -> GitTree {
        // Paths are relative to -C, including projects nested inside a larger repository.
        let output = try text(["ls-tree", "-rtz", commit.id, "--", "."])
        var tree = GitTree()
        for record in output.split(separator: "\0") {
            guard let tab = record.firstIndex(of: "\t") else { continue }
            let fields = record[..<tab].split(separator: " ")
            let path = String(record[record.index(after: tab)...])
            guard fields.count == 3, path != "./" else { continue }
            let parent = path.split(separator: "/").dropLast().joined(separator: "/")
            tree.children[parent, default: []].append(
                GitEntry(id: path, object: String(fields[2]), kind: String(fields[1])))
        }
        for parent in tree.children.keys {
            tree.children[parent]?.sort {
                if $0.directory != $1.directory { return $0.directory }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return tree
    }

    func contents(_ entry: GitEntry) throws -> Data {
        if entry.kind == "commit" { return Data("Subproject commit \(entry.object)".utf8) }
        let size = try text(["cat-file", "-s", entry.object]).trimmingCharacters(in: .newlines)
        guard let bytes = Int(size), bytes <= 32 * 1024 * 1024 else { throw Failure.large }
        return try run(["cat-file", "blob", entry.object])
    }

    func changes(_ commit: GitCommit) throws -> String {
        try text(["show", "--format=", "--no-ext-diff", "--no-textconv", "--no-color",
                  "--relative", "--first-parent", commit.id, "--", "."])
    }
}
