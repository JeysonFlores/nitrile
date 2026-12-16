import Foundation

enum ProjectHistory {
    static var recent: [URL] {
        (UserDefaults.standard.stringArray(forKey: "projects.recent") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func missingFolders(in roots: [URL]) async -> Set<String> {
        await Task.detached(priority: .userInitiated) {
            Set(roots.compactMap { root -> String? in
                var directory: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: root.path, isDirectory: &directory)
                return exists && directory.boolValue ? nil : root.path
            })
        }.value
    }

    static func forget(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        let remaining = recent.map(\.path).filter { !paths.contains($0) }
        UserDefaults.standard.set(remaining, forKey: "projects.recent")
    }

    static func record(_ root: URL) {
        let root = root.standardizedFileURL
        ActiveProjects().insert(root)
        let paths = [root.path] + recent.map(\.path).filter { $0 != root.path }
        UserDefaults.standard.set(Array(paths.prefix(10)), forKey: "projects.recent")
    }
}

// Active projects are independent of the capped recent-project list. Persist each
// change immediately so quitting does not depend on the order windows disappear.
struct ActiveProjects {
    private let defaults: UserDefaults
    private let key = "projects.active"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: key) == nil, let previous = defaults.url(forKey: "projects.last") {
            defaults.set([Self.path(previous)], forKey: key)
            defaults.removeObject(forKey: "projects.last")
        }
    }

    private static func path(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private var paths: Set<String> {
        get { Set(defaults.stringArray(forKey: key) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: key) }
    }

    var roots: [URL] {
        let unique = Set(paths.map { Self.path(URL(fileURLWithPath: $0, isDirectory: true)) })
        if unique != paths { paths = unique }
        return unique.sorted().map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    @MainActor
    func existingRoots() async -> [URL] {
        let candidates = roots
        let missing = await ProjectHistory.missingFolders(in: candidates)
        if !missing.isEmpty { paths.subtract(missing) }
        let current = paths
        return candidates.filter { current.contains($0.path) }
    }

    func insert(_ root: URL) {
        paths.insert(Self.path(root))
    }

    func remove(_ root: URL) {
        paths.remove(Self.path(root))
    }
}
