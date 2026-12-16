import SwiftUI
import PDFKit
import Quartz
import class SwiftTerm.LocalProcessTerminalView

extension Color {
    static let panelBackground = Color(nsColor: .textBackgroundColor)
}

struct Shell: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    let directory: URL
    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 160))
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.startProcess(executable: "/bin/zsh", args: ["-l"], currentDirectory: directory.path)
        return view
    }
    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        // SwiftTerm caches RGB values, so resolve the dynamic color on appearance changes.
        let resolved = Color.panelBackground.resolve(in: context.environment)
        let background = NSColor(cgColor: resolved.cgColor)?.usingColorSpace(.sRGB) ?? .textBackgroundColor
        let foreground: NSColor = colorScheme == .dark ? .white : .black
        guard view.nativeBackgroundColor != background || view.nativeForegroundColor != foreground else { return }
        view.nativeBackgroundColor = background
        view.nativeForegroundColor = foreground
        view.caretColor = foreground
        view.caretTextColor = background
        view.layer?.backgroundColor = background.cgColor
        view.needsDisplay = true
    }
    static func dismantleNSView(_ view: LocalProcessTerminalView, coordinator: ()) {
        view.terminate()
    }
}

struct Preview: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFView {
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = false
        view.pageShadowsEnabled = false
        view.backgroundColor = .white
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {}
}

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

struct SidebarRowHover: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(scheme == .dark ? 0.18 : 0.09))
                    .opacity(hovered ? 1 : 0)
                    .animation(.easeOut(duration: 0.12), value: hovered)
            }
            .onHover { hovered = $0 }
    }
}

struct AssetPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView, context: Context) {}
}

struct SlidingSwitch<Option: Hashable, Segment: View>: View {
    @Binding var selection: Option
    let options: [Option]
    var accented = true
    @ViewBuilder let label: (Option) -> Segment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    private func segment(_ value: Option) -> some View {
        label(value)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { value in
                Button { selection = value } label: { segment(value) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .foregroundStyle(.secondary)
        .overlay {
            // Reveal the selected ink only where the sliding background covers it.
            HStack(spacing: 0) {
                ForEach(options, id: \.self) { segment($0) }
            }
            .foregroundStyle(accented ? Color.white : Color.primary)
            .background(accented ? Color.accentColor : Color(nsColor: .controlBackgroundColor)
                .mix(with: .primary, by: 0.07))
            .mask {
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(options.count)
                    let index = options.firstIndex(of: selection) ?? 0
                    let offset = direction == .leftToRight ? index : options.count - 1 - index
                    RoundedRectangle(cornerRadius: 5)
                        .frame(width: width)
                        .position(x: width * (CGFloat(offset) + 0.5), y: proxy.size.height / 2)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: index)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(height: accented ? 26 : 25)
        .padding(accented ? 3 : 0)
        .background(.primary.opacity(accented ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8))
    }
}
