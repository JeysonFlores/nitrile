import Foundation
import Observation

struct GitFilter {
    var branch: String?
    var search = ""
    var limit = 100
}

@MainActor
@Observable
final class GitHistoryModel {
    private(set) var overview: GitOverview?
    private(set) var commits: [GitCommit] = []
    private(set) var pending = true
    private(set) var failure: String?
    private(set) var refresh = UUID()

    func branch(for filter: GitFilter) -> GitBranch? {
        guard let overview else { return nil }
        return overview.branches.first { $0.id == (filter.branch ?? overview.current) }
            ?? overview.branches.first { $0.id == overview.current } ?? overview.branches.first
    }

    func refreshHistory() {
        overview = nil
        clearCommits()
        refresh = UUID()
    }

    func clearCommits() {
        commits = []
    }

    func load(from repo: GitRepository, filter: GitFilter) async {
        let query = filter.search, limit = filter.limit
        pending = true
        failure = nil
        do {
            if overview == nil {
                let result = try await Task.detached { try repo.overview() }.value
                try Task.checkCancellation()
                overview = result
            }
            if let branch = branch(for: filter) {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(200)) }
                let history = try await Task.detached {
                    try repo.commits(branch, limit: limit + 1, search: query)
                }.value
                try Task.checkCancellation()
                commits = history
            } else { commits = [] }
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
        pending = false
    }
}
