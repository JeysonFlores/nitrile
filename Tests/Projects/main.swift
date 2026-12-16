import Foundation
import CryptoKit

let manager = FileManager.default
let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
defer { try? manager.removeItem(at: root) }

let suite = "dev.nitrile.active-tests." + UUID().uuidString
let preferences = UserDefaults(suiteName: suite)!
defer { preferences.removePersistentDomain(forName: suite) }
preferences.set(root, forKey: "projects.last")
let active = ActiveProjects(defaults: preferences)
precondition(active.roots.count == 1 && preferences.object(forKey: "projects.last") == nil)
active.insert(root)
active.insert(root.appendingPathComponent("chapters/..", isDirectory: true))
let second = root.appendingPathComponent("Second", isDirectory: true)
active.insert(second)
precondition(ActiveProjects(defaults: preferences).roots.count == 2)
active.remove(root)
precondition(active.roots.map(\.lastPathComponent) == ["Second"])
active.remove(second)
precondition(ActiveProjects(defaults: preferences).roots.isEmpty)
print("Active project migration, persistence, deduplication and close passed")

let items = ProjectConfig.all
for item in items {
    let hash = SHA256.hash(data: Data(item.symbol.utf8)).map { String(format: "%02x", $0) }.joined()
    precondition(hash == item.id)
}
let fraction = items.first { $0.symbol == "½" }!
precondition(fraction.code == #"\frac{a}{b}"#)
precondition(localizedName(fraction.names, languages: ["es-MX"]) == "Fracción")
precondition(localizedName(fraction.names, languages: ["fr"]) == "Fraction")

let dirac = ["⟨ψ|": #"\bra{\psi}"#, "|ψ⟩": #"\ket{\psi}"#,
             "⟨φ": #"\braket{\phi|\psi}"#, "|⟩⟨": #"\ket{\psi}\bra{\phi}"#]
for (symbol, command) in dirac {
    let item = items.first { $0.symbol == symbol }!
    precondition(item.code == command)
    precondition(ProjectConfig(selected: [item.id]).skeleton.contains(#"\usepackage{braket}"#))
}

let selected = Set(items.filter { ["Cₙ", "[ ]"].contains($0.symbol) }.map(\.id))
let config = ProjectConfig(selected: selected)
try config.create(at: root, new: true)
let loaded = try ProjectConfig.read(root)
precondition(loaded.groups.count == 1 && loaded.groups[0].items.count == 2)
precondition(loaded.formulas.split(separator: "*").count == 2)
let source = try ProjectConfig.source(in: root)!
active.insert(root)
active.insert(second) // This folder is missing.
active.insert(source) // A regular file cannot be a project folder.
let available = await active.existingRoots()
precondition(available.count == 1 && available.first?.lastPathComponent == root.lastPathComponent)
precondition(ActiveProjects(defaults: preferences).roots == available)
active.remove(root)
active.insert(second)
let noFolders = await active.existingRoots()
precondition(noFolders.isEmpty && active.roots.isEmpty)
print("Startup skips missing directories and regular files, preserving existing folders")

let latex = try String(contentsOf: source, encoding: .utf8)
precondition(!latex.contains("geometry"))
let margins = items.first { $0.symbol == "◈" }!
precondition(ProjectConfig(selected: [margins.id]).skeleton.contains(#"\usepackage[margin=1in]{geometry}"#))
precondition(latex.components(separatedBy: #"\usepackage{amsmath}"#).count == 2)
precondition(!latex.contains("graphicx"))
precondition(ProjectConfig.root(containing: root.appendingPathComponent("sub/file.tex"))?.path == root.standardizedFileURL.path)
do {
    try ProjectConfig(selected: []).create(at: root, new: false)
    fatalError("Replaced existing project")
} catch CocoaError.fileWriteFileExists {}

let existing = root.appendingPathComponent("existing", isDirectory: true)
try manager.createDirectory(at: existing, withIntermediateDirectories: false)
let file = existing.appendingPathComponent("notes.tex")
try Data("unchanged".utf8).write(to: file)
try ProjectConfig(selected: []).create(at: existing, new: false)
let empty = try ProjectConfig.read(existing)
let original = try String(contentsOf: file, encoding: .utf8)
precondition(empty.groups.isEmpty && original == "unchanged")
precondition(!manager.fileExists(atPath: existing.appendingPathComponent("main.tex").path))
let custom = #"{"formulas":"unknown","custom":{"½":{"name":{"en":"Example","es":"Ejemplo"},"latex":"\\hello","deps":[{"name":"ignore"}]}}}"#
try Data(custom.utf8).write(to: existing.appendingPathComponent("Nitrile"))
let updated = try ProjectConfig.read(existing)
precondition(updated.groups.count == 1 && updated.groups.first?.id == "custom")
let formula = updated.groups[0].items[0]
precondition(formula.code == #"\hello"# && formula.dependencies.isEmpty)
precondition(localizedName(formula.names, languages: ["es"]) == "Ejemplo")
print("Project creation, hashes, dependencies, filtering, localization and custom formulas passed")

func render() throws {
    let process = Process()
    process.currentDirectoryURL = root
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["pdflatex", "-no-shell-escape", "-halt-on-error", "-interaction=batchmode", source.lastPathComponent]
    try process.run()
    process.waitUntilExit()
    precondition(process.terminationStatus == 0 && manager.fileExists(atPath: root.appendingPathComponent("main.pdf").path))
}

if CommandLine.arguments.contains("--render") || CommandLine.arguments.contains("--snippets") {
    try render()
    print("Generated main.tex rendered successfully")
}

if CommandLine.arguments.contains("--snippets") {
    // Supply the external files referenced by the image, input and listing templates.
    try manager.copyItem(at: root.appendingPathComponent("main.pdf"), to: root.appendingPathComponent("image.pdf"))
    try manager.createDirectory(at: root.appendingPathComponent("sections"), withIntermediateDirectories: false)
    try Data("Methods".utf8).write(to: root.appendingPathComponent("sections/methods.tex"))
    try Data("print(1)".utf8).write(to: root.appendingPathComponent("source.py"))

    let mathGroups: Set<String> = ["constants", "algebra", "calculus", "physics", "quantum-physics"]
    var fragments: [String] = []
    func check(_ body: String, selected: Set<String>) throws {
        let template = ProjectConfig(selected: selected).skeleton
        let document = template.replacingOccurrences(of: #"\null"#, with: "\\null\n" + body)
        try Data(document.utf8).write(to: source)
        try render()
    }
    for group in Builtins.groups {
        for item in group.items {
            let body = mathGroups.contains(group.id) ? "\\[\(item.code)\\]" : item.code
            try check(body, selected: [item.id])
            fragments.append(body)
        }
    }
    try check(fragments.joined(separator: "\n\n"), selected: Set(items.map(\.id)))
    print("Rendered \(items.count) snippets individually and together")
}
