import SwiftUI
import PDFKit

struct SnapshotEditor: View {
    let snapshot: GitSnapshot
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(snapshot.selected?.name ?? snapshot.commit.shortID, systemImage: "chevron.left.forwardslash.chevron.right")
                    .fontWeight(.thin).lineLimit(1)
                Spacer()
                Text("Read-only").foregroundStyle(.secondary)
            }.padding(.horizontal).frame(height: 42)
            Divider()
            Group {
                if let entry = snapshot.selected {
                    HistoricalFile(repository: snapshot.repository, entry: entry).id(entry)
                } else if let failure = snapshot.failure {
                    Text(failure)
                } else if snapshot.tree == nil {
                    ProgressView()
                } else {
                    ContentUnavailableView("Select a file from this version", systemImage: "doc.text")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.background(Color.panelBackground)
    }
}

private struct HistoricalFile: View {
    let repository: GitRepository
    let entry: GitEntry
    @State private var selection = SourceSelection()
    @State private var source: String?
    @State private var image: NSImage?
    @State private var pdf: PDFView?
    @State private var failure: String?

    var body: some View {
        Group {
            if let source {
                SourceEditor(text: .constant(source), selection: selection, readOnly: true,
                             file: repository.root.appendingPathComponent(entry.id))
            } else if let pdf {
                Preview(view: pdf)
            } else if let image {
                Image(nsImage: image).resizable().scaledToFit().padding()
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else { ProgressView() }
        }
        .task {
            do {
                let data = try await Task.detached { try repository.contents(entry) }.value
                try Task.checkCancellation()
                if data.starts(with: "%PDF-".utf8), let document = PDFDocument(data: data) {
                    let view = PDFView()
                    view.document = document
                    pdf = view
                } else if !data.contains(0), let text = String(data: data, encoding: .utf8) {
                    source = text
                } else if let bitmap = NSImage(data: data) {
                    image = bitmap
                } else { throw GitRepository.Failure.unreadable }
            } catch { failure = error.localizedDescription }
        }
    }
}
