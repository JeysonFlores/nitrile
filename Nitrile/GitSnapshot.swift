import SwiftUI
import PDFKit

@Observable final class GitSnapshot {
    let repository: GitRepository
    let commit: GitCommit
    var tree: GitTree?
    var selected: GitEntry?
    var failure: String?
    var expanded = Set<String>()

    init(repository: GitRepository, commit: GitCommit) {
        self.repository = repository
        self.commit = commit
    }

    func install(_ tree: GitTree, matching file: URL?) {
        self.tree = tree
        let prefix = repository.root.path + "/"
        if let path = file?.standardizedFileURL.path, path.hasPrefix(prefix) {
            selected = tree.file(String(path.dropFirst(prefix.count)))
        }
        selected = selected ?? tree.file("main.tex")
        var parent = selected?.id.split(separator: "/").dropLast() ?? []
        while !parent.isEmpty {
            expanded.insert(parent.joined(separator: "/"))
            parent = parent.dropLast()
        }
    }
}

struct SnapshotToolbar: View {
    let commit: GitCommit
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Viewing historical version · \(commit.shortID)").font(.subheadline.weight(.semibold))
                HStack(spacing: 4) {
                    Text("Read-only")
                    Text(verbatim: "·")
                    Text(commit.date, format: .dateTime.month().day().year().hour().minute())
                }.font(.caption)
            }
            .foregroundStyle(Color.primary.mix(with: .orange, by: 0.55))
            Button("Back to working copy", action: back)
                .buttonStyle(WorkingCopyButtonStyle()).controlSize(.small)
        }
        .fixedSize()
    }
}

private struct WorkingCopyButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.accentColor.mix(with: .black, by: hovered ? 0.15 : 0))
            .padding(.horizontal, 6).padding(.vertical, 4)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

struct SnapshotBrowser: View {
    @Bindable var snapshot: GitSnapshot
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(snapshot.repository.root.lastPathComponent).bold().lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(verbatim: snapshot.commit.shortID).font(.caption.monospaced()).foregroundStyle(.secondary)
            }.padding(.horizontal, 14).frame(height: 42)
            Divider()
            if let tree = snapshot.tree {
                ScrollView {
                    SnapshotRows(tree: tree, parent: "", expanded: $snapshot.expanded, selected: $snapshot.selected)
                        .padding(8)
                }.background(Color.panelBackground)
            } else {
                if let failure = snapshot.failure { Text(failure).padding() }
                else { ProgressView().controlSize(.small).padding() }
                Spacer()
            }
        }
    }
}

private struct SnapshotRows: View {
    let tree: GitTree
    let parent: String
    @Binding var expanded: Set<String>
    @Binding var selected: GitEntry?

    var body: some View {
        let entries = tree.children[parent] ?? []
        LazyVStack(alignment: .leading, spacing: 1) {
            if entries.isEmpty { Text("Empty folder").foregroundStyle(.secondary).padding(6) }
            ForEach(entries) { entry in
                let isOpen = expanded.contains(entry.id)
                Button {
                    if !entry.directory { selected = entry }
                    else if isOpen { expanded.remove(entry.id) }
                    else { expanded.insert(entry.id) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                            .font(.caption2).frame(width: 10).opacity(entry.directory ? 1 : 0)
                        Image(systemName: entry.directory ? "folder.fill" : "doc")
                            .foregroundStyle(Color.accentColor).frame(width: 16)
                        Text(verbatim: entry.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6).frame(height: 28)
                    .background(selected == entry ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).modifier(SidebarRowHover()).help(entry.id)
                if entry.directory && isOpen {
                    SnapshotRows(tree: tree, parent: entry.id, expanded: $expanded, selected: $selected)
                        .padding(.leading, 14)
                }
            }
        }
    }
}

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
                SourceEditor(text: .constant(source), selection: selection, readOnly: true)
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
