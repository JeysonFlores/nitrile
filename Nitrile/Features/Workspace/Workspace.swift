import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct Workspace: View {
    @State private var closer = ProjectCloser()
    @Binding var document: Manuscript
    let file: URL?
    @State private var selection = SourceSelection()
    @State private var pdf = PDFView()
    @State private var chat = ChatModel()
    @State private var build = BuildModel()
    @State private var layout = WorkspaceLayout.load()
    @State private var session = UUID()
    @State private var started = false
    @State private var folder: URL?
    @State private var request: ProjectRequest?
    @State private var groups = Builtins.groups
    @Environment(\.openWindow) private var openWindow
    private var projectDirectory: URL? {
        (folder ?? document.project ?? file?.deletingLastPathComponent())?.standardizedFileURL
    }
    @State private var snapshot: GitSnapshot?
    @State private var gitFilter = GitFilter()
    @State private var asset: URL?
    @State private var switching = false
    @State private var configObservation: NSKeyValueObservation?

    var body: some View {
        HStack(spacing: 0) {
            if layout.sidebar {
                let minimumWidth: CGFloat = layout.sidebarTab == .agent ? 326 : 248
                let sidebarWidth = max(layout.sidebarWidth, minimumWidth)
                ProjectSidebar(chat: chat, source: { document.source }, root: projectDirectory, file: file, groups: groups, insert: { snippet in
                    guard snapshot == nil else { return }
                    asset = nil
                    selection.insert(snippet)
                }, tab: $layout.sidebarTab, snapshot: snapshot, filter: $gitFilter,
                   openVersion: openVersion, chooseFolder: chooseFolder, refresh: refresh, selectFile: selectFile, asset: $asset)
                .disabled(switching)
                .frame(width: sidebarWidth)
                PaneDivider(vertical: true, position: sidebarWidth, label: String(localized: "Sidebar width")) {
                    layout.sidebarWidth = min(344, max(minimumWidth, $0))
                }
            }
            GeometryReader { workspace in
                let width = workspace.size.width - 1
                let editorWidth = min(width - 280, max(270, (width * layout.editorFraction).rounded()))
                let height = workspace.size.height - 1
                let maxConsole = min(500, height - 300)
                let consoleHeight = min(maxConsole, layout.consoleHeight)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        editor.frame(width: layout.preview ? editorWidth : workspace.size.width)
                        if layout.preview {
                            PaneDivider(vertical: true, position: editorWidth, label: String(localized: "Editor width")) {
                                layout.editorFraction = min(width - 280, max(270, $0)) / width
                            }
                            preview.frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    if layout.console {
                        PaneDivider(vertical: false, position: height - consoleHeight, label: String(localized: "Console divider")) {
                            layout.consoleHeight = min(maxConsole, max(110, height - $0))
                        }
                    }
                    panel
                        .frame(height: layout.console ? consoleHeight : 0)
                        .clipped().opacity(layout.console ? 1 : 0)
                }
                .frame(width: workspace.size.width, height: workspace.size.height)
                .disabled(snapshot != nil)
                .opacity(snapshot == nil ? 1 : 0)
                .accessibilityHidden(snapshot != nil)
                .overlay {
                    if let snapshot { SnapshotEditor(snapshot: snapshot) }
                }
            }
        }
        .background(WindowLayoutObserver(layout: $layout))
        .frame(minWidth: 900, minHeight: 580)
        .background(LinearGradient(colors: [Color.accentColor.opacity(0.09), .cyan.opacity(0.045)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Toggle sidebar", systemImage: "sidebar.left") { layout.sidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                    .help("Toggle sidebar")
            }
            if let snapshot {
                ToolbarItem(placement: .principal) {
                    SnapshotToolbar(commit: snapshot.commit) { openVersion(nil) }
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItemGroup {
                Button("Preview", systemImage: "rectangle.righthalf.inset.filled") { layout.preview.toggle() }
                    .disabled(snapshot != nil)
                Button("Terminal", systemImage: "terminal") { layout.console.toggle() }
                    .keyboardShortcut("\u{60}")
                    .disabled(snapshot != nil)
            }
            ToolbarItem {
                Button(action: compile) {
                    Label(build.running ? String(localized: "Compiling") : String(localized: "Compile"), systemImage: "play.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(build.running || snapshot != nil)
                .keyboardShortcut("r")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .onDisappear { chat.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            chat.stop()
        }
        .onChange(of: chat.revision) {
            refresh()
            if let root = projectDirectory { DocumentFileOperations.reloadAgentChanges(in: root) }
        }
        .onChange(of: projectDirectory) {
            chat.open(projectDirectory)
            snapshot = nil
            gitFilter = GitFilter()
        }
        .task(id: snapshot?.commit.id) {
            guard let version = snapshot else { return }
            do {
                let tree = try await Task.detached(priority: .userInitiated) {
                    try version.repository.tree(version.commit)
                }.value
                guard !Task.isCancelled else { return }
                version.install(tree, matching: asset ?? file)
            } catch {
                guard !Task.isCancelled else { return }
                version.failure = error.localizedDescription
            }
        }
        .modifier(ProjectLauncher(request: $request))
        .focusedSceneValue(\.closeProject, closeProject)
        .onChange(of: document.source) {
            build.clearIssues()
        }
        .onChange(of: file) {
            build.clearIssues()
        }
        .onAppear {
            if !started {
                started = true
                folder = document.project ?? file.flatMap(ProjectConfig.root(containing:))
                chat.open(projectDirectory)
                if let folder { ProjectHistory.record(folder) }
                refresh()
                if file == nil && folder == nil { compile() }
            }
        }
    }

    var editor: some View {
        VStack(spacing: 0) {
            HStack {
                Label {
                    Text((asset ?? file)?.lastPathComponent ?? String(localized: "Source"))
                        .fontWeight(.thin)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } icon: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right").fontWeight(.thin)
                }
                Spacer()
                if asset != nil {
                    Button("Back to source", systemImage: "xmark") { asset = nil }
                        .labelStyle(.iconOnly).help("Back to source")
                } else {
                    if build.running { ProgressView().controlSize(.small) }
                    Text(build.running ? String(localized: "Compiling…") : build.status.title).foregroundStyle(.secondary)
                }
            }.padding(.horizontal).frame(height: 42)
            Divider()
            SourceEditor(text: $document.source, selection: selection, file: file,
                         issues: build.issues, live: { build.liveIssues = $0 })
                .disabled(switching || asset != nil)
                .background(Color.panelBackground)
                .overlay {
                    if let asset { AssetPreview(url: asset).id(asset).background(.background) }
                }
        }
    }

    var preview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                let stale = build.rendered != nil && build.rendered != document.source
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Label("Preview", systemImage: "doc.richtext").fontWeight(.thin)
                        if stale {
                            Text("Out of date").font(.caption).foregroundStyle(.secondary)
                        }
                    }.fixedSize()
                    Text(stale ? String(localized: "Out of date") : String(localized: "Preview")).fontWeight(stale ? .bold : .thin).fixedSize()
                    Image(systemName: stale ? "clock.badge.exclamationmark" : "doc.richtext")
                        .fontWeight(stale ? .regular : .thin)
                        .help(stale ? String(localized: "Preview is out of date") : String(localized: "Preview"))
                }
                Spacer(minLength: 0)
                ControlGroup {
                    Button("Zoom out", systemImage: "minus") { pdf.zoomOut(nil) }
                    Button("Fit", systemImage: "arrow.up.left.and.arrow.down.right") { pdf.autoScales = true }
                    Button("Zoom in", systemImage: "plus") { pdf.zoomIn(nil) }
                }.labelsHidden().fixedSize().layoutPriority(1).disabled(build.rendered == nil)
                Button(action: export) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.glass).fixedSize().layoutPriority(1)
                .disabled(build.rendered == nil).accessibilityLabel("Export PDF").help("Export PDF")
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 42, maxHeight: 42)
            Divider()
            Color.panelBackground.overlay {
                Preview(view: pdf).opacity(build.rendered == nil ? 0 : 1)
                if build.rendered == nil {
                    ContentUnavailableView(build.running ? String(localized: "Rendering…") : String(localized: "Compile to preview"),
                                           systemImage: "doc.richtext")
                }
            }
        }
    }

    var panel: some View {
        VStack(spacing: 0) {
            HStack {
                SlidingSwitch(selection: $layout.tab, options: ConsoleTab.allCases, accented: false) { tab in
                    Text(tab.title).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(width: 264)
                Spacer()
                if layout.tab == .terminal, projectDirectory != nil {
                    Button { session = UUID() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }
                        .accessibilityLabel("Restart shell")
                        .help("Restart shell in project folder")
                }
                Button { layout.console = false } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24)
                }
                .accessibilityLabel("Hide")
                .help("Hide panel")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 42, maxHeight: 42)
            Divider().padding(.horizontal, 12)
            Color.clear.overlay {
                if let projectDirectory {
                    Shell(directory: projectDirectory)
                        .padding(.top, 6)
                        .padding(.horizontal, 16)
                        .id(projectDirectory).id(session)
                        .opacity(layout.tab == .terminal ? 1 : 0)
                        .allowsHitTesting(layout.tab == .terminal)
                        .accessibilityHidden(layout.tab != .terminal)
                } else if layout.tab == .terminal {
                    HStack {
                        Text("Open a folder to start the terminal.").foregroundStyle(.secondary)
                        Button("Choose Folder…", action: chooseFolder)
                    }
                }
                if layout.tab == .log {
                    BuildLog(log: build.log, issues: build.buildIssues, navigate: navigate)
                } else if layout.tab == .problems {
                    ProblemsPanel(issues: build.issues, failed: build.status == .failed && !build.buildIssues.isEmpty,
                                  hasPreview: build.rendered != nil, navigate: navigate)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: layout.tab)
        }
        .background(Color.panelBackground)
    }

    private func openVersion(_ commit: GitCommit?) {
        guard !switching else { return }
        if let commit, let root = projectDirectory {
            chat.stop()
            selection.view?.window?.makeFirstResponder(nil)
            if snapshot?.commit != commit {
                snapshot = GitSnapshot(repository: GitRepository(root: root), commit: commit)
            }
            layout.sidebarTab = .files
        } else {
            snapshot = nil
        }
    }

    private func chooseFolder() {
        request = .choose(new: false, directory: projectDirectory)
    }

    private func refresh() {
        guard let root = projectDirectory,
              FileManager.default.fileExists(atPath: root.appendingPathComponent("Nitrile").path)
        else { groups = Builtins.groups; return }
        do {
            groups = try ProjectConfig.read(root).groups
        } catch {
            groups = []
            NSAlert(error: error).runModal()
        }
    }

    private func closeProject() {
        guard let native = selection.view?.window?.windowController?.document as? NSDocument else { return }
        let root = projectDirectory
        closer.close(native) {
            if let root { ActiveProjects().remove(root) }
            openWindow(id: "welcome")
        }
    }

    func compile() {
        guard snapshot == nil else { return }
        build.compile(file: file, source: { document.source }, display: pdf.displayPreview) {
            layout.tab = build.buildIssues.isEmpty ? .log : .problems
            layout.console = true
        }
    }

    func export() {
        let save = NSSavePanel()
        save.allowedContentTypes = [.pdf]
        save.nameFieldStringValue = (file?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled")) + ".pdf"
        if save.runModal() == .OK, let url = save.url, pdf.document?.write(to: url) != true {
            NSAlert(error: CocoaError(.fileWriteUnknown)).runModal()
        }
    }
}

extension Workspace {
    @MainActor
    func navigate(_ issue: Problem) {
        guard snapshot == nil else { return }
        guard issue.line != nil else { layout.tab = .log; return }
        if issue.belongs(to: file) {
            asset = nil
            (selection.view as? SourceTextView)?.jump(to: issue)
        } else if let destination = issue.file {
            selectFile(destination, jump: issue)
        }
    }

    func selectFile(_ url: URL) { selectFile(url, jump: nil) }

    @MainActor
    func selectFile(_ url: URL, jump: Problem?) {
        guard snapshot == nil, !switching else { return }
        if url.standardizedFileURL == file?.standardizedFileURL {
            asset = nil
            return
        }
        if ["pdf", "jpg", "jpeg", "png", "gif", "tiff", "heic", "webp"].contains(url.pathExtension.lowercased()) {
            asset = url
            return
        }
        guard let view = selection.view,
              let native = view.window?.windowController?.document as? NSDocument,
              let type = native.fileType else {
            NSAlert(error: CocoaError(.fileReadUnknown)).runModal()
            return
        }
        if let other = NSDocumentController.shared.document(for: url), other !== native {
            other.showWindows()
            return
        }

        switching = true
        Task { @MainActor in
            defer { switching = false }
            do {
                guard try await DocumentSwitch.prepare(for: url, document: native, type: type, view: view) else { return }

                // Reuse the window's document so native Save, autosave and the title follow the editor.
                let root = projectDirectory
                let nextType = Manuscript.contentType(for: url).identifier
                try native.revert(toContentsOf: url, ofType: nextType)
                native.fileType = nextType
                folder = root
                native.fileURL = url
                native.fileModificationDate = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                configObservation = nil
                if url.standardizedFileURL == root?.appendingPathComponent("Nitrile").standardizedFileURL {
                    configObservation = native.observe(\.fileModificationDate, options: [.new]) { _, _ in
                        DispatchQueue.main.async {
                            if let root, let config = try? ProjectConfig.read(root) {
                                groups = config.groups
                            }
                        }
                    }
                }
                native.undoManager?.removeAllActions()
                view.undoManager?.removeAllActions()
                NSDocumentController.shared.noteNewRecentDocumentURL(url)
                asset = nil
                build.reset()
                pdf.document = nil
                view.setSelectedRange(NSRange(location: 0, length: 0))
                view.scrollToBeginningOfDocument(nil)
                view.window?.makeFirstResponder(view)
                if let jump {
                    DispatchQueue.main.async {
                        (view as? SourceTextView)?.jump(to: jump)
                    }
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
