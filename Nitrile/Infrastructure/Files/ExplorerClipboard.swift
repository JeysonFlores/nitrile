import AppKit

// Only a cut made in Nitrile can turn Paste into a move. Replacing the clipboard cancels it.
@MainActor
final class ExplorerClipboard {
    static let shared = ExplorerClipboard(board: .general)
    private let board: NSPasteboard
    private var cutChange: Int?

    init(board: NSPasteboard) { self.board = board }

    var file: URL? {
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              urls.count == 1 else { return nil }
        return urls.first
    }
    var moving: Bool { cutChange == board.changeCount }

    func put(_ url: URL, cut: Bool) {
        board.clearContents()
        board.writeObjects([url as NSURL])
        cutChange = cut ? board.changeCount : nil
    }

    func putPath(_ path: String) {
        board.clearContents()
        board.setString(path, forType: .string)
    }

    func finishMove(_ url: URL) {
        if moving && file == url { board.clearContents() }
    }
}
