import Foundation

// Lines are one-based for display. Columns use the UTF-16 offsets shared by AppKit and LSP.
struct Problem: Hashable {
    var file: URL?
    var line: Int?
    var start: Int?
    var end: Int?
    var message: String
    var warning = false
    var origin = "pdfLaTeX"
    var logLine: String?
    var command: String?

    var location: String {
        let name = file?.lastPathComponent ?? String(localized: "Untitled")
        return line.map { String(localized: "\(name) · Line \($0)") } ?? name
    }

    func belongs(to url: URL?) -> Bool {
        file?.standardizedFileURL == url?.standardizedFileURL
    }

    static func merge(build: [Problem], live: [Problem]) -> [Problem] {
        var seen = Set<String>()
        return (build + live).filter {
            let key = "\($0.file?.path ?? ""):\($0.line ?? 0):\($0.start ?? -1):\($0.message.lowercased())"
            return seen.insert(key).inserted
        }.sorted {
            if $0.warning != $1.warning { return !$0.warning }
            return ($0.line ?? Int.max) < ($1.line ?? Int.max)
        }
    }
}

struct SourceLines {
    let starts: [Int]
    let length: Int

    init(_ text: String) {
        var offsets = [0]
        var previousCR = false
        for (index, unit) in text.utf16.enumerated() {
            if unit == 10 && previousCR { offsets.removeLast() }
            if unit == 10 || unit == 13 { offsets.append(index + 1) }
            previousCR = unit == 13
        }
        starts = offsets
        length = text.utf16.count
    }

    func index(at offset: Int) -> Int {
        var low = 0, high = starts.count
        while low + 1 < high {
            let mid = (low + high) / 2
            if starts[mid] <= offset { low = mid } else { high = mid }
        }
        return low
    }

    func range(for issue: Problem, in text: NSString) -> NSRange? {
        guard let line = issue.line, line > 0, line <= starts.count else { return nil }
        let base = starts[line - 1]
        var limit = line < starts.count ? starts[line] : length
        while limit > base && [10, 13].contains(text.character(at: limit - 1)) { limit -= 1 }
        let start = min(limit - base, max(0, issue.start ?? 0))
        let end = min(limit - base, max(start, issue.end ?? (limit - base)))
        if end > start { return NSRange(location: base + start, length: end - start) }
        if limit == base { return NSRange(location: base, length: 0) }
        return text.rangeOfComposedCharacterSequence(at: min(limit - 1, base + start))
    }
}

enum CompilerDiagnostics {
    static func parse(_ output: String, input: URL, file: URL?, source: String) -> [Problem] {
        let rows = output.components(separatedBy: .newlines)
        let lines = SourceLines(source)
        let text = source as NSString
        let directory = file?.deletingLastPathComponent() ?? input.deletingLastPathComponent()
        var problems: [Problem] = []
        for (i, row) in rows.enumerated() {
            if let match = row.firstMatch(of: #/^(.+?):([0-9]+):\s*(.+)$/#),
               let number = Int(match.2) {
                let message = String(match.3)
                guard !message.hasPrefix("==>"), !message.contains("Fatal error occurred") else { continue }
                let path = String(match.1)
                let url = URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL
                let primary = url == input.standardizedFileURL
                var issue = Problem(file: primary ? file : url, line: number, message: message, logLine: row)
                // TeX prints the end of the failing command just before its context line break.
                if primary, message.contains("Undefined control sequence"),
                   let range = lines.range(for: issue, in: text),
                   let context = rows.dropFirst(i + 1).prefix(8).first(where: { $0.hasPrefix("l.\(number) ") }),
                   let command = context.firstMatch(of: #/\\[a-zA-Z@]+$/#) {
                    let token = String(command.0)
                    issue.command = token
                    let found = text.range(of: token, range: range)
                    if found.location != NSNotFound {
                        issue.start = found.location - range.location
                        issue.end = NSMaxRange(found) - range.location
                    }
                }
                problems.append(issue)
            } else if let warning = row.firstMatch(of: #/^(?:LaTeX(?: Font)?|Package \S+|Class \S+) Warning: (.+) on input line ([0-9]+)\.?$/#) {
                problems.append(Problem(file: file, line: Int(warning.2), message: String(warning.1),
                                        warning: true, logLine: row))
            } else if let box = row.firstMatch(of: #/^((?:Over|Under)full .+?) at lines? ([0-9]+)/#) {
                problems.append(Problem(file: file, line: Int(box.2), message: String(box.1),
                                        warning: true, logLine: row))
            }
        }
        return problems
    }
}
