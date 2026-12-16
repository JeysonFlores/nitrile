import SwiftUI

enum BuildStatus {
    case ready, compiled, failed

    var title: String {
        switch self {
        case .ready: String(localized: "Ready")
        case .compiled: String(localized: "Compiled")
        case .failed: String(localized: "Build failed")
        }
    }
}

struct ProblemsPanel: View {
    let issues: [Problem]
    let failed: Bool
    let hasPreview: Bool
    let navigate: (Problem) -> Void

    private var errors: Int { issues.filter { !$0.warning }.count }
    private var warnings: Int { issues.count - errors }

    var body: some View {
        if issues.isEmpty {
            Label("No problems reported", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        severityIcon(warning: errors == 0)
                        Text(failed ? BuildStatus.failed.title : String(localized: "Problems"))
                            .fontWeight(.semibold)
                        Spacer()
                        if errors > 0 {
                            Text(String(localized: "\(errors) errors"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        if warnings > 0 {
                            Text(String(localized: "\(warnings) warnings"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal, 3)

                    ForEach(issues, id: \.self) { issue in
                        Button { navigate(issue) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                severityIcon(warning: issue.warning)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(issue.command == nil ? issue.message : String(localized: "Undefined control sequence"))
                                        .fontWeight(.medium)
                                    Text(issue.location).font(.callout).foregroundStyle(.secondary)
                                    if let command = issue.command {
                                        Text("Unrecognized command \(command).")
                                    }
                                    Text(issue.line == nil ? String(localized: "Show build log") : String(localized: "Jump to source"))
                                        .font(.callout).foregroundStyle(.secondary).padding(.top, 3)
                                }
                                Spacer(minLength: 0)
                            }
                            .multilineTextAlignment(.leading)
                            .padding(10)
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(SidebarRowHover())
                        .help(issue.origin)
                    }
                    if failed && hasPreview {
                        Label("Showing last successful PDF compilation", systemImage: "doc.plaintext")
                            .font(.callout).foregroundStyle(.secondary).padding(.leading, 3)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
        }
    }

    private func severityIcon(warning: Bool) -> some View {
        Image(systemName: warning ? "exclamationmark.triangle" : "xmark.circle")
            .foregroundStyle(warning ? Color.orange : Color.red)
            .accessibilityLabel(warning ? String(localized: "Warning") : String(localized: "Error"))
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
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                .padding(.horizontal, 16)
        }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "nitrile-log", let index = Int(url.lastPathComponent),
                  issues.indices.contains(index) else { return .discarded }
            navigate(issues[index])
            return .handled
        })
    }
}
