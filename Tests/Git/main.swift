import Foundation

let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: base) }
let repo = GitRepository(root: base)

@discardableResult
func git(_ args: String...) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.currentDirectoryURL = base
    process.arguments = ["-c", "user.name=Test", "-c", "user.email=test@example.org",
                         "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"] + args
    process.environment = ["HOME": base.path, "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1"]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let result = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    precondition(process.terminationStatus == 0)
    return result
}

func check(_ condition: @autoclosure () throws -> Bool, line: UInt = #line) rethrows {
    let ok = try condition()
    precondition(ok, "Failed Git check on line \(line)")
}

func write(_ path: String, _ contents: String) throws {
    try Data(contents.utf8).write(to: base.appendingPathComponent(path))
}

try check(repo.overview() == nil)
try git("init", "-q", "-b", "main")
try check(repo.overview()!.branches.isEmpty)
let folder = base.appendingPathComponent("Paper", isDirectory: true)
try FileManager.default.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
try write("Paper/main.tex", "old")
try write("Paper/chapters/ch 1.tex", "unchanged")
try write("Paper/.hidden", "hidden")
try write("outside.tex", "outside")
try git("add", ".")
try git("commit", "-qm", "Initial")
try git("branch", "other/topic")
try write("Paper/main.tex", "second")
try git("commit", "-qam", "Révision")
try git("rm", "-q", "Paper/main.tex")
try git("commit", "-qm", "Delete")
try write("Paper/.hidden", "staged")
try git("add", "Paper/.hidden")
try write("Paper/chapters/ch 1.tex", "unsaved to Git")
try write("Paper/draft.tex", "untracked")
let before = try git("status", "--porcelain=v1", "-b")
let index = try git("write-tree")
let project = GitRepository(root: folder)
let overview = try project.overview()!
check(overview.current == "refs/heads/main" && overview.changes == 3)
let main = overview.branches.first { $0.name == "main" }!
let other = overview.branches.first { $0.name == "other/topic" }!
let commits = try project.commits(main, limit: 20)
check(commits.map(\.subject) == ["Delete", "Révision", "Initial"])
try check(project.commits(main, limit: 1).count == 1)
try check(project.commits(main, limit: 2, search: "rév") == [commits[1]])
try check(project.commits(other, limit: 2) == [commits[2]])
let tree = try project.tree(commits[1])
check(tree.children[""]?.first?.name == "chapters")
check(tree.file("outside.tex") == nil && tree.file("draft.tex") == nil)
check(tree.file(".hidden") != nil)
try check(project.contents(tree.file("main.tex")!) == Data("second".utf8))
try check(project.contents(tree.file("chapters/ch 1.tex")!) == Data("unchanged".utf8))
try check(project.tree(commits[0]).file("main.tex") == nil)
try check(project.changes(commits[1]).contains("+second"))
try check(repo.tree(commits[2]).file("Paper/main.tex") != nil)
try check(git("status", "--porcelain=v1", "-b") == before)
try check(git("write-tree") == index)
try check(String(contentsOf: folder.appendingPathComponent("chapters/ch 1.tex"), encoding: .utf8) == "unsaved to Git")
print("Git branches, history, snapshots, diffs and working copy preservation passed")
