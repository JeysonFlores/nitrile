import Foundation
import CryptoKit

let manager = FileManager.default
let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
defer { try? manager.removeItem(at: root) }

let items = ProjectConfig.all
for item in items {
    let hash = SHA256.hash(data: Data(item.symbol.utf8)).map { String(format: "%02x", $0) }.joined()
    precondition(hash == item.id)
}
let fraction = items.first { $0.symbol == "½" }!
precondition(fraction.code == #"\frac{a}{b}"#)
precondition(localizedName(fraction.names, languages: ["es-MX"]) == "Fracción")
precondition(localizedName(fraction.names, languages: ["fr"]) == "Fraction")

let selected = Set(items.filter { ["∑", "[ ]"].contains($0.symbol) }.map(\.id))
let config = ProjectConfig(selected: selected)
try config.create(at: root, new: true)
let loaded = try ProjectConfig.read(root)
precondition(loaded.groups.count == 1 && loaded.groups[0].items.count == 2)
precondition(loaded.formulas.split(separator: "*").count == 2)
let source = try ProjectConfig.source(in: root)!
let latex = try String(contentsOf: source, encoding: .utf8)
precondition(latex.contains(#"\usepackage[margin=1in]{geometry}"#))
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

if CommandLine.arguments.contains("--render") {
    let process = Process()
    process.currentDirectoryURL = root
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["pdflatex", "-halt-on-error", "-interaction=batchmode", source.lastPathComponent]
    try process.run()
    process.waitUntilExit()
    precondition(process.terminationStatus == 0 && manager.fileExists(atPath: root.appendingPathComponent("main.pdf").path))
    print("Generated main.tex rendered successfully")
}
