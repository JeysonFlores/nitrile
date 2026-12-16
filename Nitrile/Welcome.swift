import SwiftUI

struct ProjectRequest: Identifiable {
    let root: URL
    let new: Bool
    var id: URL { root }

    @MainActor static func choose(new: Bool, directory: URL? = nil) -> Self? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = directory
        panel.prompt = new ? String(localized: "Choose Parent Folder") : String(localized: "Open Project")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        if !new { return Self(root: folder, new: false) }

        let prompt = NSAlert()
        prompt.messageText = String(localized: "Name your project")
        prompt.informativeText = folder.path
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = String(localized: "Project name")
        prompt.accessoryView = field
        prompt.window.initialFirstResponder = field
        prompt.addButton(withTitle: String(localized: "Continue"))
        prompt.addButton(withTitle: String(localized: "Cancel"))
        while prompt.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let root = folder.appendingPathComponent(name, isDirectory: true)
            if !name.isEmpty, ![".", ".."].contains(name), !name.contains("/"),
               !FileManager.default.fileExists(atPath: root.path) {
                return Self(root: root, new: true)
            }
            prompt.informativeText = String(localized: "Enter a valid name for a new folder.")
        }
        return nil
    }
}

struct ProjectLauncher: ViewModifier {
    @Binding var request: ProjectRequest?
    var didOpen: () -> Void = {}
    @Environment(\.openDocument) private var openDocument
    @Environment(\.newDocument) private var newDocument
    @State private var setup: ProjectRequest?

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.id, initial: true) {
                guard let pending = request else { return }
                request = nil
                if !pending.new && !FileManager.default.fileExists(atPath: pending.root.path) {
                    NSAlert(error: CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: pending.root.path])).runModal()
                } else if pending.new || !FileManager.default.fileExists(atPath: pending.root.appendingPathComponent("Nitrile").path) {
                    setup = pending
                } else {
                    launch(pending.root)
                }
            }
            .sheet(item: $setup) { pending in
                FormulaPicker(project: pending) {
                    setup = nil
                    launch(pending.root)
                }
            }
    }

    private func launch(_ root: URL) {
        Task { @MainActor in
            do {
                let source = try await Task.detached {
                    _ = try ProjectConfig.read(root)
                    return try ProjectConfig.source(in: root)
                }.value
                if let source {
                    try await openDocument(at: source)
                } else {
                    newDocument(Manuscript(project: root))
                }
                ProjectHistory.record(root)
                didOpen()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

struct Welcome: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var request: ProjectRequest?
    @State private var recent = ProjectHistory.recent
    private static var checkedLaunch = false

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 86, height: 86)
            VStack(spacing: 5) {
                Text("Welcome to Nitrile").font(.largeTitle.bold())
                Text("a beautiful LaTeX editor designed for macOS").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Last opened projects").font(.headline).padding(.horizontal, 8)
                if recent.isEmpty {
                    Text("No recent projects").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        ForEach(recent, id: \.self) { root in
                            Button {
                                request = ProjectRequest(root: root, new: false)
                            } label: {
                                HStack {
                                    Image(systemName: "folder").foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading) {
                                        Text(root.lastPathComponent).fontWeight(.medium)
                                        Text(root.path).font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }.padding(8).contentShape(Rectangle())
                            }.buttonStyle(.plain).modifier(SidebarRowHover())
                        }
                    }
                }
            }.padding(12).frame(height: 170).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            Button("Create new project") { request = .choose(new: true) }
                .buttonStyle(.glassProminent).controlSize(.large)
            Button("Open Project…") { request = .choose(new: false) }.buttonStyle(.link)
        }
        .padding(32).frame(width: 470)
        .background(Color.accentColor.opacity(0.045))
        .modifier(ProjectLauncher(request: $request) { dismissWindow(id: "welcome") })
        .onAppear {
            recent = ProjectHistory.recent
            guard !Self.checkedLaunch else { return }
            Self.checkedLaunch = true
            if let root = ProjectHistory.last, FileManager.default.fileExists(atPath: root.path) {
                request = ProjectRequest(root: root, new: false)
            }
        }
    }
}

private struct FormulaPicker: View {
    let project: ProjectRequest
    let complete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set(ProjectConfig.all.map(\.id))
    @State private var expanded = Set(Builtins.groups.map(\.id))

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Select formulas").font(.title.bold())
            Text(project.root.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            if !project.new {
                Label("These formulas may require LaTeX packages. Add any missing imports to your document manually.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            List {
                ForEach(Builtins.groups) { group in
                    DisclosureGroup(isExpanded: membership(group.id, in: $expanded)) {
                        ForEach(group.items) { item in
                            Toggle(isOn: membership(item.id, in: $selected)) {
                                HStack {
                                    Text(verbatim: item.symbol).foregroundStyle(Color.accentColor).frame(width: 32)
                                    Text(item.name)
                                    Spacer()
                                    Text(verbatim: item.preview).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }.toggleStyle(.checkbox)
                        }
                    } label: {
                        let ids = Set(group.items.map(\.id))
                        let all = ids.isSubset(of: selected)
                        Button {
                            if all { selected.subtract(ids) } else { selected.formUnion(ids) }
                        } label: {
                            Label(group.title, systemImage: all ? "checkmark.square.fill" :
                                    (ids.isDisjoint(with: selected) ? "square" : "minus.square.fill"))
                                .font(.headline).foregroundStyle(Color.accentColor)
                        }.buttonStyle(.plain)
                    }
                }
            }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                Button(selected.isEmpty ? String(localized: "Select all") : String(localized: "Clear selection")) {
                    selected = selected.isEmpty ? Set(ProjectConfig.all.map(\.id)) : []
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(project.new ? String(localized: "Create Project") : String(localized: "Open Project")) {
                    do {
                        try ProjectConfig(selected: selected).create(at: project.root, new: project.new)
                        complete()
                    } catch {
                        NSAlert(error: error).runModal()
                    }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 530, height: 540)
    }

    private func membership(_ id: String, in values: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(id) }, set: { enabled in
            if enabled { values.wrappedValue.insert(id) } else { values.wrappedValue.remove(id) }
        })
    }
}
