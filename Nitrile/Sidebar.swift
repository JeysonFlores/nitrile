import UniformTypeIdentifiers
import SwiftUI

private struct NameSession {
    let id = UUID()
    let url: URL
    let action: ExplorerMenu.Action
}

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
    @State private var editingName: NameSession?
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
                    rootActions(root)
                    Divider()
                    Button("Choose Folder…", action: chooseFolder)
                    Button("Paste") { perform(.paste, on: root, root: root) }
                    Button("Reveal in Finder") { reveal(root) }
                    Toggle("Show Hidden Files", isOn: $showHidden)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.borderless).padding(.horizontal, 14).frame(height: 42)
            .contentShape(Rectangle())
            .contextMenu { rootActions(root) }
            Divider()
            ScrollViewReader { proxy in
                GeometryReader { viewport in
                    ScrollView {
                        VStack(spacing: 0) {
                            FolderRows(directory: root, file: asset ?? file, showHidden: showHidden,
                                       expanded: $expanded, editingName: $editingName, commit: commitName) { action, url in
                                perform(action, on: url, root: root)
                            }.id(revision).padding(8)
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .contextMenu { rootActions(root) }
                        }
                        .frame(minHeight: viewport.size.height, alignment: .top)
                    }
                }
                .onChange(of: editingName?.id) {
                    if let id = editingName?.id { proxy.scrollTo(id) }
                }
            }.background(Color.panelBackground)
        }
        .disabled(changingFiles)
        .onDisappear { editingName = nil }
        .onChange(of: root) { expanded.removeAll(); editingName = nil }
        .onChange(of: showHidden) { revision += 1 }
    }

    @ViewBuilder
    private func rootActions(_ root: URL) -> some View {
        ForEach(ExplorerMenu.Action.options(directory: true, root: true), id: \.rawValue) { action in
            if action == .createFolder { Divider() }
            Button(action.title(directory: true, expanded: true)) { perform(action, on: root, root: root) }
        }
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
            case .createFolder, .createFile:
                if item != root { expanded.insert(item) }
                editingName = NameSession(url: item, action: action)
            case .rename:
                guard item != root else { return }
                editingName = NameSession(url: item, action: action)
            case .delete:
                if item != root && ExplorerMenu.confirmTrash(item) { change(item, to: nil) }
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

    private func commitName(_ session: NameSession, _ destination: URL) {
        guard editingName?.id == session.id, !changingFiles, snapshot == nil else { return }
        editingName = nil
        if session.action == .rename {
            change(session.url, to: destination)
            return
        }
        changingFiles = true
        let directory = session.action == .createFolder
        Task { @MainActor in
            defer { changingFiles = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ExplorerFiles.create(destination, directory: directory)
                }.value
                if destination.lastPathComponent.hasPrefix(".") { showHidden = true }
                revision += 1
            } catch { NSAlert(error: error).runModal() }
        }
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
    @Binding var editingName: NameSession?
    let commit: (NameSession, URL) -> Void
    let perform: (ExplorerMenu.Action, URL) -> Void
    @State private var entries: [ProjectEntry]?
    @State private var failure: String?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            let creating = editingName?.url == directory && editingName?.action != .rename
            if creating, let session = editingName {
                nameRow(session, directory: session.action == .createFolder)
            }
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.secondary)
            } else if let entries {
                if entries.isEmpty && !creating { Text("Empty folder").foregroundStyle(.secondary).padding(6) }
                ForEach(entries) { entry in
                    if let session = editingName, session.action == .rename, session.url == entry.url {
                        nameRow(session, directory: entry.directory)
                    } else {
                        row(entry)
                    }
                    if entry.directory && expanded.contains(entry.url) {
                        FolderRows(directory: entry.url, file: file, showHidden: showHidden,
                                   expanded: $expanded, editingName: $editingName, commit: commit,
                                   perform: perform).padding(.leading, 14)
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

    private func nameRow(_ session: NameSession, directory: Bool) -> some View {
        InlineName(session: session, directory: directory,
                   expanded: session.action == .rename && expanded.contains(session.url), commit: commit) {
            if editingName?.id == session.id { editingName = nil }
        }.id(session.id)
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

        return Button { run(.open) } label: {
            HStack(spacing: 6) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.caption2).frame(width: 10).opacity(entry.directory ? 1 : 0)
                Image(systemName: entry.directory ? "folder.fill" : "doc")
                    .foregroundStyle(Color.accentColor).frame(width: 16)
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(current ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .modifier(SidebarRowHover())
        .overlay { ExplorerSecondaryClick(directory: entry.directory, expanded: isOpen, run: run) }
        .help(url.path)
    }
}

private struct InlineName: View {
    let session: NameSession
    let directory: Bool
    let expanded: Bool
    let commit: (NameSession, URL) -> Void
    let cancel: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption2).frame(width: 10).opacity(directory ? 1 : 0)
                Image(systemName: directory ? "folder.fill" : "doc")
                    .foregroundStyle(Color.accentColor).frame(width: 16)
                NameField(session: session, directory: directory, submit: submit, cancel: cancel)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 6).frame(height: 28)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red).padding(.horizontal, 6)
            }
        }
    }

    private func submit(_ name: String) {
        error = nil
        guard session.action != .rename || name != session.url.lastPathComponent else { cancel(); return }
        do {
            let destination = try session.action == .rename
                ? ExplorerFiles.renamed(session.url, name: name)
                : ExplorerFiles.child(of: session.url, name: name, directory: directory)
            let caseChange = session.action == .rename && name.caseInsensitiveCompare(session.url.lastPathComponent) == .orderedSame
            if !caseChange && FileManager.default.fileExists(atPath: destination.path) {
                error = String(localized: "That name is already in use.")
                return
            }
            commit(session, destination)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct NameField: NSViewRepresentable {
    let session: NameSession
    let directory: Bool
    let submit: (String) -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field(string: session.action == .rename ? session.url.lastPathComponent : "")
        let title = session.action.title(directory: directory, expanded: false)
        field.placeholderString = title
        field.directory = directory
        field.bezelStyle = .roundedBezel
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel(title)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
    }

    final class Field: NSTextField {
        var directory = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // Wait until the menu has dismissed and the row is in the window.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, window.makeFirstResponder(self),
                      let editor = currentEditor() else { return }
                let name = stringValue as NSString
                let stem = directory ? stringValue : name.deletingPathExtension
                editor.selectedRange = NSRange(location: 0, length: stem.utf16.count)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NameField
        init(_ parent: NameField) { self.parent = parent }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)): parent.submit(textView.string)
            case #selector(NSResponder.cancelOperation(_:)): parent.cancel()
            default: return false
            }
            return true
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            parent.cancel()
        }
    }
}

// Leave primary clicks to the SwiftUI row, including its keyboard and accessibility actions.
private struct ExplorerSecondaryClick: NSViewRepresentable {
    let directory: Bool
    let expanded: Bool
    let run: (ExplorerMenu.Action) -> Void

    func makeNSView(context: Context) -> MenuView { MenuView() }
    func updateNSView(_ view: MenuView, context: Context) { view.actions = self }

    final class MenuView: NSView {
        var actions: ExplorerSecondaryClick?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let actions else { return nil }
            let menu = NSMenu()
            for action in ExplorerMenu.Action.options(directory: actions.directory) {
                if !menu.items.isEmpty && [.cut, .createFolder, .copyPath, .rename, .reveal].contains(action) {
                    menu.addItem(.separator())
                }
                let title = action.title(directory: actions.directory, expanded: actions.expanded)
                let item = menu.addItem(withTitle: title, action: #selector(choose), keyEquivalent: "")
                item.target = self
                item.tag = action.rawValue
            }
            return menu
        }

        @objc private func choose(_ sender: NSMenuItem) {
            if let action = ExplorerMenu.Action(rawValue: sender.tag) { actions?.run(action) }
        }
    }
}
