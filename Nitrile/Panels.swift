import SwiftUI
import PDFKit
import Quartz
import class SwiftTerm.LocalProcessTerminalView

extension Color {
    static let panelBackground = Color(nsColor: .textBackgroundColor)
}

struct Shell: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    let directory: URL?
    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 160))
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        let cwd = directory ?? FileManager.default.homeDirectoryForCurrentUser
        view.startProcess(executable: "/bin/zsh", args: ["-c", "cd -- \"$1\" && exec /bin/zsh -l", "zsh", cwd.path])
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
    private let groups: [(String, [(String, String, String)])] = [
        ("Structure", [
            ("§", "Section", #"\section{Title}"#),
            ("¶", "Subsection", #"\subsection{Title}"#),
            ("•", "Bullet list", "\\begin{itemize}\n  \\item First item\n\\end{itemize}"),
            ("▦", "Table", "\\begin{tabular}{ll}\n  A & B \\\\\n  C & D\n\\end{tabular}"),
            ("▧", "Image", #"\includegraphics[width=\linewidth]{image.pdf}"#)
        ]),
        ("Mathematics", [
            ("½", "Fraction", #"\frac{a}{b}"#),
            ("√", "Square root", #"\sqrt{x}"#),
            ("∑", "Summation", #"\sum_{i=1}^{n} i"#),
            ("∫", "Integral", #"\int_a^b f(x)\,dx"#),
            ("∞", "Limit", #"\lim_{x\to\infty} f(x)"#),
            ("∂", "Derivative", #"\frac{\partial f}{\partial x}"#),
            ("[ ]", "Matrix", #"\begin{bmatrix}a & b \\ c & d\end{bmatrix}"#),
            ("±", "Quadratic formula", #"x = \frac{-b \pm \sqrt{b^2-4ac}}{2a}"#),
            ("π", "Euler’s identity", #"e^{i\pi}+1=0"#)
        ]),
        ("Formatting", [
            ("B", "Bold", #"\textbf{text}"#),
            ("𝑖", "Italic", #"\textit{text}"#),
            ("⌘", "Code", #"\texttt{code}"#)
        ])
    ]

    var body: some View {
        VStack(spacing: 0) {
            TextField("Find a snippet", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .frame(height: 42)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups.indices, id: \.self) { index in
                        let group = groups[index]
                        let rows = group.1.filter { query.isEmpty || $0.1.localizedCaseInsensitiveContains(query) || $0.2.localizedCaseInsensitiveContains(query) }
                        if !rows.isEmpty {
                            SnippetSection(title: group.0, query: query) {
                                ForEach(rows, id: \.1) { symbol, name, code in
                                    Button { insert(index == 1 ? "$\(code)$" : code) } label: {
                                        HStack(spacing: 10) {
                                            Text(symbol).font(.system(size: 17, design: .serif))
                                                .foregroundStyle(Color.accentColor).frame(width: 24)
                                            Text(name)
                                            Spacer()
                                        }.frame(height: 30).padding(.horizontal, 6).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .modifier(SidebarRowHover())
                                    .help(code)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.panelBackground)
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

    init(title: String, query: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.query = query
        self.content = content()
        _expanded = AppStorage(wrappedValue: true, "snippets.expanded.\(title)")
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
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(SidebarRowHover())
            .accessibilityValue(visible ? "Expanded" : "Collapsed")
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
    let width: CGFloat
    @ViewBuilder let label: (Option) -> Segment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    private let spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(options, id: \.self) { value in
                Button { selection = value } label: {
                    label(value)
                        .frame(width: width, height: 24)
                        .foregroundStyle(selection == value ? Color.white : Color.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .background {
            let index = CGFloat(options.firstIndex(of: selection) ?? 0)
            let distance = (index - CGFloat(options.count - 1) / 2) * (width + spacing)
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor)
                .frame(width: width)
                .offset(x: direction == .leftToRight ? distance : -distance)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: selection)
        .padding(3)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
    }
}
