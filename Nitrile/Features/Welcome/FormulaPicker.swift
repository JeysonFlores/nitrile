import SwiftUI

struct FormulaPicker: View {
    let project: ProjectRequest
    let complete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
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
                    guard !creating else { return }
                    creating = true
                    let config = ProjectConfig(selected: selected)
                    let root = project.root
                    let new = project.new
                    Task { @MainActor in
                        defer { creating = false }
                        do {
                            try await Task.detached(priority: .userInitiated) {
                                try config.create(at: root, new: new)
                            }.value
                            complete()
                        } catch {
                            NSAlert(error: error).runModal()
                        }
                    }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 530, height: 540)
        .disabled(creating)
        .interactiveDismissDisabled(creating)
    }

    private func membership(_ id: String, in values: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(id) }, set: { enabled in
            if enabled { values.wrappedValue.insert(id) } else { values.wrappedValue.remove(id) }
        })
    }
}
