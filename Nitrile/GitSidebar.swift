import SwiftUI

struct GitFilter {
    var branch: String?
    var search = ""
    var limit = 100
}

struct GitSidebar: View {
    let repository: GitRepository
    @Binding var filter: GitFilter
    let selected: GitCommit?
    let open: (GitCommit?) -> Void
    @State private var overview: GitOverview?
    @State private var commits: [GitCommit] = []
    @State private var pending = true
    @State private var failure: String?
    @State private var refresh = UUID()
    @State private var diff: GitCommit?

    private var branch: GitBranch? {
        guard let overview else { return nil }
        return overview.branches.first { $0.id == (filter.branch ?? overview.current) }
            ?? overview.branches.first { $0.id == overview.current } ?? overview.branches.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if let overview {
                header(overview)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Button { open(nil) } label: {
                            timeline(current: true, active: selected == nil) {
                                Text("Working copy").fontWeight(.medium)
                                Text("Changed files: \(overview.changes)").foregroundStyle(.secondary)
                            }
                        }
                        ForEach(commits.prefix(filter.limit)) { commit in
                            Button { open(commit) } label: {
                                timeline(current: false, active: selected?.id == commit.id) {
                                    Text(commit.subject.isEmpty ? commit.shortID : commit.subject)
                                        .fontWeight(.medium).lineLimit(2)
                                    Text(commit.date, format: .dateTime.month().day().year().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(verbatim: commit.shortID).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                }
                            }
                            .help(commit.subject)
                        }
                        if commits.count > filter.limit {
                            Button("Load more") { filter.limit += 100 }.padding(12)
                        } else if commits.isEmpty && !pending && failure == nil {
                            Text("No versions found").foregroundStyle(.secondary).padding(12)
                        }
                    }.buttonStyle(.plain)
                }
                if let selected {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Selected version").textCase(.uppercase).font(.caption).foregroundStyle(.secondary)
                        Text(selected.subject).fontWeight(.medium).lineLimit(1)
                        Button("View changes", systemImage: "doc.badge.plus") { diff = selected }
                        Button("Open this version", systemImage: "clock.arrow.circlepath") { open(selected) }
                    }
                    .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
            } else if !pending && failure == nil {
                Text("This directory doesn’t have version control.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
            if pending { ProgressView().controlSize(.small).padding() }
            if let failure { Text(failure).foregroundStyle(.secondary).padding() }
        }
        .task(id: Request(refresh: refresh, branch: filter.branch, search: filter.search, limit: filter.limit)) {
            let repo = repository, query = filter.search, limit = filter.limit
            pending = true
            failure = nil
            do {
                if overview == nil {
                    let result = try await Task.detached { try repo.overview() }.value
                    try Task.checkCancellation()
                    overview = result
                }
                if let branch {
                    if !query.isEmpty { try await Task.sleep(for: .milliseconds(200)) }
                    let history = try await Task.detached {
                        try repo.commits(branch, limit: limit + 1, search: query)
                    }.value
                    try Task.checkCancellation()
                    commits = history
                } else { commits = [] }
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
            pending = false
        }
        .sheet(item: $diff) { commit in GitChanges(repository: repository, commit: commit) }
    }

    private struct Request: Equatable {
        let refresh: UUID
        let branch: String?
        let search: String
        let limit: Int
    }

    private func header(_ info: GitOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Version History").font(.headline)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") {
                    overview = nil
                    commits = []
                    refresh = UUID()
                }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Refresh history")
            }
            HStack(spacing: 7) {
                BranchIcon().foregroundStyle(Color.accentColor)
                Menu {
                    ForEach(info.branches) { option in
                        Button {
                            guard option.id != branch?.id else { return }
                            filter.branch = option.id
                            filter.limit = 100
                            commits = []
                        } label: {
                            if option.id == branch?.id { Label(option.name, systemImage: "checkmark") }
                            else { Text(verbatim: option.name) }
                        }
                    }
                } label: {
                    Text(branch?.name ?? String(localized: "No commits"))
                        .lineLimit(1).truncationMode(.middle)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.leading, 4).background(Color.panelBackground)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .disabled(info.branches.isEmpty)
                .accessibilityLabel("Branch")
            }.padding(8).background(Color.panelBackground, in: RoundedRectangle(cornerRadius: 7))
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search versions", text: $filter.search).textFieldStyle(.plain)
                    .onChange(of: filter.search) { filter.limit = 100 }
            }.padding(8).background(Color.panelBackground, in: RoundedRectangle(cornerRadius: 7))
            Text("History").font(.caption).textCase(.uppercase).foregroundStyle(.secondary)
        }.padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func timeline<Content: View>(current: Bool, active: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 9).padding(.trailing, 8).padding(.leading, 30)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .top) {
                    Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1).padding(.top, current ? 17 : 0)
                    Circle().fill(current ? Color.panelBackground : active ? Color.accentColor : Color.gray)
                        .overlay { if current { Circle().stroke(Color.accentColor, lineWidth: 1.5) } }
                        .frame(width: 8, height: 8).padding(.top, 13)
                }.padding(.leading, 12)
            }
            .background(active ? Color.accentColor.opacity(0.11) : .clear)
            .contentShape(Rectangle()).modifier(SidebarRowHover())
    }
}

struct BranchIcon: View {
    var body: some View {
        Path { path in
            for center in [CGPoint(x: 3, y: 3), CGPoint(x: 13, y: 3), CGPoint(x: 3, y: 13)] {
                path.addEllipse(in: CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4))
            }
            path.move(to: CGPoint(x: 3, y: 5))
            path.addLine(to: CGPoint(x: 3, y: 11))
            path.move(to: CGPoint(x: 13, y: 5))
            path.addCurve(to: CGPoint(x: 5, y: 12), control1: CGPoint(x: 13, y: 10), control2: CGPoint(x: 6, y: 8))
        }.stroke(lineWidth: 1.45).frame(width: 16, height: 16)
    }
}

private struct GitChanges: View {
    let repository: GitRepository
    let commit: GitCommit
    @Environment(\.dismiss) private var dismiss
    @State private var output: AttributedString?

    var body: some View {
        VStack {
            HStack {
                Text(commit.subject).font(.headline).lineLimit(1)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if let output {
                ScrollView([.horizontal, .vertical]) {
                    Text(output).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else { ProgressView().frame(maxHeight: .infinity) }
        }
        .padding().frame(width: 700, height: 460)
        .task {
            do {
                let diff = try await Task.detached {
                    DiffHighlight.render(try repository.changes(commit))
                }.value
                output = diff.characters.isEmpty ? AttributedString(localized: "No changes in this folder.") : diff
            } catch { output = AttributedString(error.localizedDescription) }
        }
    }
}
