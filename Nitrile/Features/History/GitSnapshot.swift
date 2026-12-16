import Foundation
import Observation

@Observable final class GitSnapshot {
    let repository: GitRepository
    let commit: GitCommit
    var tree: GitTree?
    var selected: GitEntry?
    var failure: String?
    var expanded = Set<String>()

    init(repository: GitRepository, commit: GitCommit) {
        self.repository = repository
        self.commit = commit
    }

    func install(_ tree: GitTree, matching file: URL?) {
        self.tree = tree
        let prefix = repository.root.path + "/"
        if let path = file?.standardizedFileURL.path, path.hasPrefix(prefix) {
            selected = tree.file(String(path.dropFirst(prefix.count)))
        }
        selected = selected ?? tree.file("main.tex")
        var parent = selected?.id.split(separator: "/").dropLast() ?? []
        while !parent.isEmpty {
            expanded.insert(parent.joined(separator: "/"))
            parent = parent.dropLast()
        }
    }
}
