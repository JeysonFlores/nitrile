import UniformTypeIdentifiers
import SwiftUI

struct ProjectSidebar: View {
    let root: URL?
    let file: URL?
    let groups: [FormulaGroup]
    let insert: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var tab: SidebarTab
    let snapshot: GitSnapshot?
    @Binding var filter: GitFilter
    let openVersion: (GitCommit?) -> Void
    @State private var query = ""
    let chooseFolder: () -> Void
    let refresh: () -> Void
    let selectFile: (URL) -> Void
    @Binding var asset: URL?
    @State private var changingFiles = false
    @State private var expanded: Set<URL> = []
    @State private var showHidden = false
    @State private var revision = 0
    var body: some View {
        VStack(spacing: 0) {
            SlidingSwitch(selection: $tab, options: SidebarTab.options(readOnly: snapshot != nil)) { option in
                switch option {
                case .files:
                    Image(systemName: "folder").accessibilityLabel("Project files").help("Project files")
                case .formulas:
                    Image(systemName: "function").accessibilityLabel("Formulas and snippets").help("Formulas and snippets")
                case .history:
                    BranchIcon().accessibilityLabel("Version History").help("Version History")
                }
            }
            .font(.system(size: 16, weight: .light))
            .padding(.horizontal, 12).padding(.vertical, 10)
            ZStack {
                if tab == .history {
                    if let root {
                        GitSidebar(repository: GitRepository(root: root), filter: $filter,
                                   selected: snapshot?.commit, open: openVersion).id(root)
                    } else {
                        Text("This directory doesn’t have version control.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                    }
                } else if tab == .files || snapshot != nil {
                    if let snapshot {
                        SnapshotBrowser(snapshot: snapshot)
                    } else if let root {
                        browser(root)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "folder").font(.title).foregroundStyle(.secondary)
                            Text("Save your document or choose a folder to browse its files.")
                                .multilineTextAlignment(.center).foregroundStyle(.secondary)
                            Button("Choose Folder…", action: chooseFolder)
                        }.padding().frame(maxHeight: .infinity)
                    }
                } else {
                    Library(insert: insert, query: $query, groups: groups)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.2), value: tab)
        }
        .background(Color.panelBackground.mix(with: .primary, by: 0.04))
    }

    private func browser(_ root: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(root.lastPathComponent).bold().lineLimit(1).truncationMode(.middle).help(root.path)
                Spacer(minLength: 0)
                Button("Refresh", systemImage: "arrow.clockwise") { revision += 1; refresh() }
                    .labelStyle(.iconOnly).help("Refresh files")
                Menu {
                    Button("Choose Folder…", action: chooseFolder)
                    Button("Paste") { perform(.paste, on: root, root: root) }
                    Button("Reveal in Finder") { reveal(root) }
                    Toggle("Show Hidden Files", isOn: $showHidden)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.borderless).padding(.horizontal, 14).frame(height: 42)
            Divider()
            ScrollView {
                FolderRows(directory: root, file: asset ?? file, showHidden: showHidden,
                           expanded: $expanded) { action, url in
                    perform(action, on: url, root: root)
                }.id(revision).padding(8)
            }.background(Color.panelBackground)
        }
        .disabled(changingFiles)
        .onChange(of: root) { expanded.removeAll() }
        .onChange(of: showHidden) { revision += 1 }
    }

    private func perform(_ action: ExplorerMenu.Action, on item: URL, root: URL) {
        guard !changingFiles, snapshot == nil else { return }
        do {
            switch action {
            case .open:
                selectFile(item)
            case .cut, .copy:
                ExplorerClipboard.shared.put(item, cut: action == .cut)
            case .copyPath:
                ExplorerClipboard.shared.putPath(item.path)
            case .copyRelativePath:
                ExplorerClipboard.shared.putPath(ExplorerFiles.relativePath(item, root: root))
            case .reveal:
                reveal(item)
            case .rename:
                guard let name = ExplorerMenu.askName(item), name != item.lastPathComponent else { return }
                change(item, to: try ExplorerFiles.renamed(item, name: name))
            case .delete:
                if ExplorerMenu.confirmTrash(item) { change(item, to: nil) }
            case .paste:
                guard let source = ExplorerClipboard.shared.file else { return }
                let folder = item == root || item.hasDirectoryPath ? item : item.deletingLastPathComponent()
                let moving = ExplorerClipboard.shared.moving
                let target = try ExplorerFiles.destination(for: source, in: folder, moving: moving)
                guard source.standardizedFileURL != target.standardizedFileURL else { return }
                change(source, to: target, copy: !moving)
            }
        } catch { NSAlert(error: error).runModal() }
    }

    private func change(_ source: URL, to destination: URL?, copy: Bool = false) {
        changingFiles = true
        Task { @MainActor in
            defer { changingFiles = false }
            do {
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
                    if let asset { self.asset = ExplorerFiles.relocated(asset, from: source, to: destination) }
                    expanded = Set(expanded.compactMap { ExplorerFiles.relocated($0, from: source, to: destination) })
                }
                if let destination { expanded.insert(destination.deletingLastPathComponent()) }
                revision += 1
                refresh()
            } catch { NSAlert(error: error).runModal() }
        }
    }

}

private func reveal(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

struct ProjectEntry: Identifiable {
    let url: URL
    let directory: Bool
    var id: URL { url }

    static func list(_ directory: URL, showHidden: Bool) throws -> [ProjectEntry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys),
            options: showHidden ? [] : [.skipsHiddenFiles])
        return urls.map { url in
            let info = try? url.resourceValues(forKeys: keys)
            return ProjectEntry(url: url, directory: info?.isDirectory == true && info?.isSymbolicLink != true)
        }.sorted {
            if $0.directory != $1.directory { return $0.directory }
            return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
    }
}

private struct FolderRows: View {
    let directory: URL
    let file: URL?
    let showHidden: Bool
    @Binding var expanded: Set<URL>
    let perform: (ExplorerMenu.Action, URL) -> Void
    @State private var entries: [ProjectEntry]?
    @State private var failure: String?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.secondary)
            } else if let entries {
                if entries.isEmpty { Text("Empty folder").foregroundStyle(.secondary).padding(6) }
                ForEach(entries) { entry in
                    row(entry)
                    if entry.directory && expanded.contains(entry.url) {
                        FolderRows(directory: entry.url, file: file, showHidden: showHidden,
                                   expanded: $expanded, perform: perform).padding(.leading, 14)
                    }
                }
            } else {
                ProgressView().controlSize(.small).padding(8)
            }
        }
        .task(id: directory) {
            let url = directory, hidden = showHidden
            failure = nil
            entries = nil
            let result = await Task.detached(priority: .userInitiated) {
                Result { try ProjectEntry.list(url, showHidden: hidden) }
            }.value
            guard !Task.isCancelled else { return }
            do { entries = try result.get() }
            catch { failure = error.localizedDescription }
        }
    }

    private func row(_ entry: ProjectEntry) -> some View {
        let url = entry.url
        let isOpen = expanded.contains(url)
        let current = url.standardizedFileURL == file?.standardizedFileURL
        func run(_ action: ExplorerMenu.Action) {
            if action == .open && entry.directory {
                if isOpen { expanded.remove(url) } else { expanded.insert(url) }
            } else {
                perform(action, url)
            }
        }

        return HStack(spacing: 0) {
            if entry.directory {
                Button { run(.open) } label: {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.caption2).frame(width: 22, height: 28).contentShape(Rectangle())
                }
                .accessibilityLabel(isOpen ? String(localized: "Collapse") : String(localized: "Expand"))
            }
            Button {
                if let action = ExplorerMenu().present(directory: entry.directory, expanded: isOpen) {
                    run(action)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: entry.directory ? "folder.fill" : "doc")
                        .foregroundStyle(Color.accentColor).frame(width: 16)
                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .padding(.leading, entry.directory ? 0 : 22).padding(.trailing, 6)
                .frame(height: 28).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .background(current ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .modifier(SidebarRowHover())
        .help(url.path)
        .contextMenu {
            ForEach(ExplorerMenu.Action.allCases, id: \.rawValue) { action in
                Button(action.title(directory: entry.directory, expanded: isOpen)) { run(action) }
            }
        }
    }
}
