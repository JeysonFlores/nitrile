import SwiftUI

struct ProblemsPanel: View {
    let issues: [Problem]
    let navigate: (Problem) -> Void

    var body: some View {
        if issues.isEmpty {
            Label("No problems reported", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(issues, id: \.self) { issue in
                        Button { navigate(issue) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: issue.warning ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(Color(nsColor: issue.color))
                                    .accessibilityLabel(issue.warning ? "Warning" : "Error")
                                Text(issue.message).multilineTextAlignment(.leading)
                                Spacer()
                                Text(issue.origin).font(.caption).foregroundStyle(.secondary)
                                Text(issue.location).monospacedDigit().lineLimit(1).truncationMode(.middle)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(SidebarRowHover())
                        .help(issue.line == nil ? "Show build log" : "Go to \(issue.location)")
                    }
                }.padding(6)
            }
        }
    }
}

struct BuildLog: View {
    let log: String
    let issues: [Problem]
    let navigate: (Problem) -> Void

    private var linkedText: AttributedString {
        var output = AttributedString(log)
        for (index, issue) in issues.enumerated() {
            guard let row = issue.logLine, let range = output.range(of: row, options: .backwards) else { continue }
            output[range].link = URL(string: "nitrile-log://issue/\(index)")
        }
        return output
    }

    var body: some View {
        ScrollView {
            Text(linkedText).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "nitrile-log", let index = Int(url.lastPathComponent),
                  issues.indices.contains(index) else { return .discarded }
            navigate(issues[index])
            return .handled
        })
    }
}
