import SwiftUI

struct Library: View {
    let insert: (String) -> Void
    @Binding var query: String

    let groups: [FormulaGroup]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter snippets", text: $query).textFieldStyle(.plain)
            }
            .padding(.horizontal, 9).frame(height: 29)
            .background(Color.panelBackground, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.13)) }
            .padding(.horizontal, 12).padding(.bottom, 7)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { group in
                        let rows = group.items.filter { $0.matches(query) }
                        if !rows.isEmpty {
                            SnippetSection(id: group.id, title: group.title, query: query) {
                                ForEach(rows) { item in
                                    Button { insert(item.code) } label: {
                                        HStack(spacing: 7) {
                                            Text(verbatim: item.symbol).font(.system(size: 18))
                                                .lineLimit(1).minimumScaleFactor(0.45)
                                                .foregroundStyle(Color.accentColor).frame(width: 24)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.name).lineLimit(1)
                                                Text(verbatim: item.preview).font(.system(size: 11))
                                                    .foregroundStyle(.secondary).lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }.frame(height: 40).padding(.horizontal, 5).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .modifier(SidebarRowHover())
                                    .help(item.code)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct SnippetSection<Content: View>: View {
    let title: String
    let query: String
    let content: Content
    @AppStorage private var expanded: Bool
    @State private var searchExpanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(id: String, title: String, query: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.query = query
        self.content = content()
        _expanded = AppStorage(wrappedValue: id == "algebra" || id == "custom", "snippets.expanded.\(id)")
    }

    var body: some View {
        let visible = query.isEmpty ? expanded : searchExpanded
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                    if query.isEmpty { expanded.toggle() } else { searchExpanded.toggle() }
                }
            } label: {
                HStack(spacing: 6) {
                    Path { path in
                        path.move(to: CGPoint(x: 4, y: 2))
                        path.addLine(to: CGPoint(x: 8, y: 6))
                        path.addLine(to: CGPoint(x: 4, y: 10))
                    }
                        .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 12, height: 12)
                        .rotationEffect(.degrees(visible ? 90 : 0), anchor: .center)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: visible)
                        .accessibilityHidden(true)
                    Text(title).font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(SidebarRowHover())
            .accessibilityValue(visible ? String(localized: "Expanded") : String(localized: "Collapsed"))
            if visible { content }
        }
        .onChange(of: query) { searchExpanded = true }
    }
}
