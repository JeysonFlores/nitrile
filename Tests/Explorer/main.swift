import AppKit

try MainActor.assumeIsolated {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = root.appendingPathComponent("chapters", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let rootActions: [ExplorerMenu.Action] = [.copyPath, .copyRelativePath, .createFolder, .createFile]
    precondition(ExplorerMenu.Action.options(directory: true, root: true) == rootActions)
    precondition(ExplorerMenu.Action.options(directory: true) == rootActions + [.rename, .delete])
    precondition(!ExplorerMenu.Action.options(directory: false).contains(.createFile))
    precondition(ExplorerFiles.relativePath(root, root: root) == ".")
    let added = try ExplorerFiles.child(of: root, name: "New notes", directory: true)
    try ExplorerFiles.create(added, directory: true)
    let child = try ExplorerFiles.child(of: added, name: "README", directory: false)
    try ExplorerFiles.create(child, directory: false)
    let empty = try Data(contentsOf: child)
    precondition(empty.isEmpty && child.lastPathComponent == "README")
    try Data("Keep".utf8).write(to: child)
    do {
        try ExplorerFiles.create(child, directory: false)
        fatalError("Overwrote existing file")
    } catch CocoaError.fileWriteFileExists {}
    let kept = try Data(contentsOf: child)
    precondition(kept == Data("Keep".utf8))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ExplorerClipboard(board: board)
    let source = root.appendingPathComponent("Résumé.tex")
    let contents = Data("unchanged".utf8)
    try contents.write(to: source)
    clipboard.put(source, cut: false)
    precondition(clipboard.file == source && !clipboard.moving)
    let copy = try ExplorerFiles.destination(for: source, in: root, moving: false)
    precondition(copy.lastPathComponent == "Résumé 2.tex")
    try ExplorerFiles.change(source, to: copy, copy: true)
    clipboard.put(copy, cut: true)
    precondition(clipboard.file == copy && clipboard.moving)
    let moved = try ExplorerFiles.destination(for: copy, in: folder, moving: true)
    try ExplorerFiles.change(copy, to: moved)
    clipboard.finishMove(copy)
    precondition(!clipboard.moving && clipboard.file == nil)
    precondition(!FileManager.default.fileExists(atPath: copy.path))
    clipboard.put(moved, cut: true)
    clipboard.putPath(ExplorerFiles.relativePath(moved, root: root))
    precondition(board.string(forType: .string) == "chapters/Résumé 2.tex" && !clipboard.moving)
    clipboard.putPath(moved.path)
    precondition(board.string(forType: .string) == moved.path)
    let renamed = try ExplorerFiles.renamed(folder, name: "Drafts")
    try ExplorerFiles.change(folder, to: renamed)
    let nested = ExplorerFiles.relocated(moved, from: folder, to: renamed)!
    let bytes = try Data(contentsOf: nested)
    precondition(bytes == contents && nested.lastPathComponent == "Résumé 2.tex")
    do {
        try ExplorerFiles.change(nested, to: source)
        fatalError("Replaced existing file")
    } catch CocoaError.fileWriteFileExists {}
    do {
        _ = try ExplorerFiles.renamed(source, name: "../outside")
        fatalError("Accepted invalid filename")
    } catch CocoaError.fileWriteInvalidFileName {}
    do {
        _ = try ExplorerFiles.destination(for: root, in: renamed, moving: false)
        fatalError("Allowed recursive copy")
    } catch CocoaError.fileWriteInvalidFileName {}
    print("Explorer clipboard, paths, copy, move, folder rename and collision checks passed")
}
