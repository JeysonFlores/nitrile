import SwiftUI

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
            let missing = await ProjectHistory.missingFolders(in: ProjectHistory.recent)
            guard !Task.isCancelled else { return }
            ProjectHistory.forget(missing)
            recent = ProjectHistory.recent
            checking = false
        }
    }

    private func choose(new: Bool) {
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
