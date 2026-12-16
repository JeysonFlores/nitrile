import AppKit
import UniformTypeIdentifiers

@MainActor
enum DocumentFileOperations {
    // Leave conflicts to AppKit when the user edited the buffer during a turn.
    static func reloadAgentChanges(in root: URL) {
        let prefix = root.standardizedFileURL.path + "/"
        for document in NSDocumentController.shared.documents where !document.isDocumentEdited {
            guard let file = document.fileURL, file.standardizedFileURL.path.hasPrefix(prefix),
                  let type = document.fileType, let previous = document.fileModificationDate,
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date != previous else { continue }
            do {
                try document.revert(toContentsOf: file, ofType: type)
                document.fileModificationDate = date
            } catch { NSAlert(error: error).runModal() }
        }
    }

    static func change(_ source: URL, to destination: URL?, copy: Bool) async throws {
        let documents = NSDocumentController.shared.documents.compactMap { document -> (NSDocument, URL)? in
            guard let url = document.fileURL, ExplorerFiles.contains(source, url) else { return nil }
            return (document, url)
        }
        try await Task.detached(priority: .userInitiated) {
            try ExplorerFiles.change(source, to: destination, copy: copy)
        }.value
        if !copy {
            ExplorerClipboard.shared.finishMove(source)
            for (document, url) in documents where document.fileURL == url {
                let newURL = ExplorerFiles.relocated(url, from: source, to: destination)
                document.fileType = newURL.map(Manuscript.contentType(for:))?.identifier ?? UTType.utf8PlainText.identifier
                document.fileURL = newURL
                if let newURL {
                    document.fileModificationDate = try? newURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                } else {
                    // Keep the editor buffer available to Save As after moving its file to Trash.
                    document.updateChangeCount(.changeDone)
                }
            }
        }
    }
}
