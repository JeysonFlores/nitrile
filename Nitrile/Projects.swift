import Foundation

func localizedName(_ names: [String: String], languages: [String] = Locale.preferredLanguages) -> String {
    for language in languages {
        if let exact = names[language] { return exact }
        if let code = Locale(identifier: language).language.languageCode?.identifier,
           let translation = names[code] { return translation }
    }
    return names["en"] ?? names.sorted(by: { $0.key < $1.key }).first?.value ?? ""
}

struct Package {
    let name: String
    let options: [String]
}

struct Formula: Identifiable {
    let id: String
    let symbol: String
    let names: [String: String]
    let preview: String
    let code: String
    let dependencies: [Package]
    var name: String { localizedName(names) }

    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, symbol, preview, code].contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct FormulaGroup: Identifiable {
    let id: String
    let names: [String: String]
    let items: [Formula]
    var title: String { localizedName(names) }
}

struct ProjectConfig: Codable {
    struct Custom: Codable {
        let name: [String: String]
        let latex: String
        let preview: String?
    }

    let formulas: String
    let custom: [String: Custom]

    static var all: [Formula] { Builtins.groups.flatMap(\.items) }

    init(selected: Set<String>) {
        formulas = Self.all.map(\.id).filter(selected.contains).joined(separator: "*")
        custom = [:]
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

    static func read(_ root: URL) throws -> Self {
        let data = try Data(contentsOf: root.appendingPathComponent("Nitrile"))
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func create(at root: URL, new: Bool) throws {
        let manager = FileManager.default
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let config = root.appendingPathComponent("Nitrile")
        if new { try manager.createDirectory(at: root, withIntermediateDirectories: false) }
        try data.write(to: config, options: .withoutOverwriting)
        if new {
            do {
                try Data(skeleton.utf8).write(to: root.appendingPathComponent("main.tex"), options: .withoutOverwriting)
            } catch {
                try? manager.removeItem(at: config)
                throw error
            }
        }
    }

    static func root(containing file: URL) -> URL? {
        var folder = file.deletingLastPathComponent().standardizedFileURL
        while folder.path != "/" {
            if (try? folder.appendingPathComponent("Nitrile").resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                return folder
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    static func source(in root: URL) throws -> URL? {
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                                options: [.skipsHiddenFiles])
        let sources = files.filter {
            ["tex", "latex"].contains($0.pathExtension.lowercased()) &&
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        return sources.first { $0.lastPathComponent == "main.tex" } ?? sources.min { $0.path < $1.path }
    }
}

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
