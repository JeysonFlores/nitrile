import SwiftUI

enum DiffHighlight {
    static func render(_ diff: String) -> AttributedString {
        var result = AttributedString()
        var inHunk = false
        var start = diff.startIndex
        while start < diff.endIndex {
            let end = diff[start...].firstIndex(where: \.isNewline).map { diff.index(after: $0) } ?? diff.endIndex
            let line = diff[start..<end]
            var run = AttributedString(String(line))
            if line.hasPrefix("diff --") {
                inHunk = false
                run.foregroundColor = .primary
                run.inlinePresentationIntent = .stronglyEmphasized
            } else if line.hasPrefix("@@") {
                inHunk = true
                run.foregroundColor = .purple
                run.backgroundColor = Color.purple.opacity(0.09)
            } else if !inHunk && (line.hasPrefix("--- ") || line.hasPrefix("+++ ")) {
                run.foregroundColor = .blue
                run.inlinePresentationIntent = .stronglyEmphasized
            } else if line.hasPrefix("+") {
                run.foregroundColor = Color(nsColor: .systemGreen).mix(with: .primary, by: 0.32)
                run.backgroundColor = Color.green.opacity(0.10)
            } else if line.hasPrefix("-") {
                run.foregroundColor = Color.red.mix(with: .primary, by: 0.22)
                run.backgroundColor = Color.red.opacity(0.10)
            } else if !inHunk || line.hasPrefix("\\") {
                run.foregroundColor = .secondary
            }
            result.append(run)
            start = end
        }
        return result
    }
}
