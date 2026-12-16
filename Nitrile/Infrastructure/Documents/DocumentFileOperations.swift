import AppKit
import UniformTypeIdentifiers

@MainActor
enum DocumentFileOperations {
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
