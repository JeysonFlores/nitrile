import SwiftUI

struct ProjectSidebar: View {
    let file: URL?
    let insert: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    private let segmentWidth: CGFloat = 50
    private let segmentSpacing: CGFloat = 2
    @Binding var files: Bool
    @State private var query = ""
    @Binding var folder: URL?
    let selectFile: (URL) -> Void
    let asset: URL?
    @State private var expanded: Set<URL> = []
    @State private var showHidden = false
    @State private var revision = 0
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: segmentSpacing) {
                segment(false, icon: "function", title: "Formulas and snippets")
                segment(true, icon: "folder", title: "Project files")
            }
            .background {
                // A single indicator can reverse mid-slide without crossfading buttons.
                RoundedRectangle(cornerRadius: 6)
                    .fill(.indigo)
                    .frame(width: segmentWidth)
                    .offset(x: (files == (direction == .leftToRight) ? 1 : -1) * (segmentWidth + segmentSpacing) / 2)
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: files)
            .padding(3)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            .frame(height: 42)
            Divider()
            ZStack {
                if files {
                    if let root = folder ?? file?.deletingLastPathComponent() {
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
                    Library(insert: insert, query: $query)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.2), value: files)
        }
    }

    private func segment(_ mode: Bool, icon: String, title: String) -> some View {
        Button { files = mode } label: {
            Image(systemName: icon)
                .frame(width: segmentWidth, height: 24)
                .foregroundStyle(files == mode ? Color.white : Color.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(files == mode ? .isSelected : [])
        .help(title)
    }

    private func browser(_ root: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(root.lastPathComponent).bold().lineLimit(1).truncationMode(.middle).help(root.path)
                Spacer(minLength: 0)
                Button("Refresh", systemImage: "arrow.clockwise") { revision += 1 }
                    .labelStyle(.iconOnly).help("Refresh files")
                Menu {
                    Button("Choose Folder…", action: chooseFolder)
                    if folder != nil && file != nil {
                        Button("Use Document Folder") { folder = nil }
                    }
                    Button("Reveal in Finder") { reveal(root) }
                    Toggle("Show Hidden Files", isOn: $showHidden)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.borderless).padding(.horizontal, 14).frame(height: 42)
            Divider()
            ScrollView {
                FolderRows(directory: root, file: asset ?? file, showHidden: showHidden,
                           expanded: $expanded, open: selectFile)
                    .id(revision).padding(8)
            }.background(.background.opacity(0.8))
        }
        .onChange(of: root) { expanded.removeAll() }
        .onChange(of: showHidden) { revision += 1 }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose Folder"
        panel.directoryURL = folder ?? file?.deletingLastPathComponent()
        if panel.runModal() == .OK { folder = panel.url }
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
    let open: (URL) -> Void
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
                                   expanded: $expanded, open: open).padding(.leading, 14)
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
        return Button {
            if entry.directory {
                if isOpen { expanded.remove(url) } else { expanded.insert(url) }
            } else if !current {
                open(url)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.caption2).frame(width: 10).opacity(entry.directory ? 1 : 0)
                Image(systemName: entry.directory ? "folder.fill" : "doc")
                    .foregroundStyle(entry.directory ? Color.indigo : Color.secondary).frame(width: 16)
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).frame(height: 28)
            .background(current ? Color.indigo.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(SidebarRowHover())
        .help(url.path)
        .contextMenu { Button("Reveal in Finder") { reveal(url) } }
    }
}
