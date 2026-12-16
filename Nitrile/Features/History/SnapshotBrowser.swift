import SwiftUI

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
