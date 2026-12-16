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

private struct WelcomeLogo: View {
    // Reuse the icon's vector layer so every system accent gets the same artwork.
    private static let mark = Bundle.main.url(forResource: "Nr", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        RoundedRectangle(cornerRadius: 17, style: .continuous)
            .fill(Color.accentColor)
            .overlay {
                if let mark = Self.mark {
                    Image(nsImage: mark).resizable().scaledToFit()
                } else {
                    Image(nsImage: NSApp.applicationIconImage).resizable()
                }
            }
            .frame(width: 70, height: 70)
            .padding(8)
            .accessibilityHidden(true)
    }
}

private struct WelcomeHeading: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let base: Color = scheme == .dark ? .white : .black
        Group {
            if reduceMotion {
                Self.heading(.accentColor)
            } else {
                Self.heading(base)
                    .keyframeAnimator(initialValue: 0.0, repeating: true) { _, amount in
                        Self.heading(base.mix(with: .accentColor, by: amount))
                    } keyframes: { _ in
                        CubicKeyframe(1.0, duration: 2)
                        CubicKeyframe(0.0, duration: 2)
                    }
            }
        }.font(.largeTitle.bold())
    }

    nonisolated private static func heading(_ color: Color) -> Text {
        let brand = Text(verbatim: "Nitrile").foregroundColor(color)
        return Text("Welcome to \(brand)", comment: "Welcome heading. The placeholder is the app name.")
    }
}

struct Welcome: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var request: ProjectRequest?
    @Environment(\.colorScheme) private var colorScheme
    @State private var recent: [URL] = []
    @State private var checking = true
    @State private var choseProject = false
    private static var checkedLaunch = false

    var body: some View {
        VStack(spacing: 16) {
            WelcomeLogo()
            VStack(spacing: 5) {
                WelcomeHeading()
                Text("a beautiful LaTeX editor designed for macOS").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Last opened projects").font(.headline).padding(.horizontal, 8)
                if checking {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Checking recent projects")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if recent.isEmpty {
                    Text("No recent projects").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(recent, id: \.self) { root in
                                RecentProjectRow(root: root) {
                                    request = ProjectRequest(root: root, new: false)
                                } removed: {
                                    recent.removeAll { $0 == root }
                                }
                                .transition(.identity)
                            }
                        }
                    }
                }
            }.padding(12).frame(height: 170)
            VStack(spacing: 10) {
                Button("Create new project") { choose(new: true) }
                    .buttonStyle(WelcomeButtonStyle(fill: .accentColor, ink: .white, hoverTint: .black))
                Button("Open Project…") { choose(new: false) }
                    .buttonStyle(WelcomeButtonStyle(fill: colorScheme == .dark ? .black : .white, ink: .accentColor))
            }
        }
        .padding(32).frame(width: 470)
        .background(Color.accentColor.opacity(0.045))
        .modifier(ProjectLauncher(request: $request) { dismissWindow(id: "welcome") })
        .task {
            checking = true
            let restore = Self.checkedLaunch ? nil : ProjectHistory.last
            let roots = ProjectHistory.recent
            let missing = await ProjectHistory.missingFolders(in: roots + [restore].compactMap { $0 })
            guard !Task.isCancelled else { return }
            ProjectHistory.forget(missing)
            recent = ProjectHistory.recent
            checking = false
            Self.checkedLaunch = true
            if let restore, !choseProject, restore == ProjectHistory.last {
                request = ProjectRequest(root: restore, new: false)
            }
        }
    }

    private func choose(new: Bool) {
        choseProject = true
        request = .choose(new: new)
    }
}

private struct RecentProjectRow: View {
    let root: URL
    let open: () -> Void
    let removed: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var removing = false
    @State private var trashHovered = false
    @State private var width: CGFloat = 0

    private func remove() {
        guard !removing else { return }
        ProjectHistory.forget([root.path])
        guard !reduceMotion else { removed(); return }
        withAnimation(.easeIn(duration: 0.22), completionCriteria: .removed) {
            removing = true
        } completion: {
            withAnimation(.easeInOut(duration: 0.2)) { removed() }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: remove) {
                Image(systemName: "trash")
                    .foregroundStyle(trashHovered ? Color.red : .secondary)
                    .frame(width: 30, height: 34)
                    .background(Color.red.opacity(trashHovered ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
            }
            .onHover { trashHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: trashHovered)
            .accessibilityLabel("Remove \(root.lastPathComponent) from recent projects")
            .help("Remove from recent projects")
            .padding(.leading, 7)
            Button(action: open) {
                HStack {
                    Image(systemName: "folder").foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading) {
                        Text(root.lastPathComponent).fontWeight(.medium).lineLimit(1)
                        Text(root.path).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }.padding(8).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .modifier(SidebarRowHover())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .offset(x: removing ? width : 0)
        .allowsHitTesting(!removing)
    }
}

private struct WelcomeButtonStyle: ButtonStyle {
    let fill: Color
    let ink: Color
    var hoverTint: Color = .accentColor
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(ink)
            .frame(width: 210, height: 36)
            .background(fill.mix(with: hoverTint, by: hovered ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 10))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
            .contentShape(Rectangle())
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
