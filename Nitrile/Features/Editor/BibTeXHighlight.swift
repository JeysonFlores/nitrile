import AppKit

enum EditorLanguage {
    case latex, bibtex

    init(file: URL?) {
        self = file?.pathExtension.lowercased() == "bib" ? .bibtex : .latex
    }

    @MainActor
    func apply(to view: NSTextView, edit: NSRange? = nil) {
        switch self {
        case .latex: LatexHighlight.apply(to: view, edit: edit)
        case .bibtex: BibTeXHighlight.apply(to: view, edit: edit)
        }
    }
}

private enum BibTeXHighlight {
    private static let tokens = try! NSRegularExpression(
        pattern: ##"\\.|@[\w-]+|[{}()=",#%]|[^\s\\@{}()=",#%]+|@"##
    )

    // Reparse the surrounding entry so multiline values stay colored after edits.
    private static func affectedRange(_ text: NSString, edit: NSRange?) -> NSRange {
        let full = NSRange(location: 0, length: text.length)
        guard let edit, edit.upperBound <= text.length else { return full }
        let lines = text.lineRange(for: edit)
        var start = lines.location
        while start > 0 {
            start = text.lineRange(for: NSRange(location: start - 1, length: 1)).location
            if text.character(at: start) == 64 { break }
        }
        var end = lines.upperBound
        while end < text.length && text.character(at: end) != 64 {
            end = text.lineRange(for: NSRange(location: end, length: 1)).upperBound
        }
        return NSRange(location: start, length: end - start)
    }

    @MainActor
    static func apply(to view: NSTextView, edit: NSRange?) {
        guard let layout = view.layoutManager else { return }
        let source = view.string
        let text = source as NSString
        let range = affectedRange(text, edit: edit)
        guard range.length > 0 else { return }
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        enum Part { case outside, entry, key, field, value, comment }
        var part = Part.outside
        var depth = 0
        var quoted = false
        var skipUntil = 0
        for match in tokens.matches(in: source, range: range) {
            let span = match.range
            guard span.location >= skipUntil else { continue }
            let token = text.substring(with: span)
            var color: NSColor = .systemGreen
            if token == "%", depth == 0, !quoted {
                skipUntil = text.lineRange(for: span).upperBound
                layout.addTemporaryAttribute(.foregroundColor, value: NSColor.secondaryLabelColor,
                    forCharacterRange: NSRange(location: span.location, length: skipUntil - span.location))
                continue
            }
            if token.hasPrefix("@"), depth == 0, !quoted {
                switch token.lowercased() {
                case "@comment": part = .comment
                case "@string": part = .field
                case "@preamble": part = .value
                default: part = .entry
                }
                color = part == .comment ? .secondaryLabelColor : .systemIndigo
            } else if part == .outside || part == .comment {
                color = .secondaryLabelColor
            } else if part == .entry && (token == "{" || token == "(") {
                part = .key
                color = .systemPurple
            } else if token == "{" {
                depth += 1
                color = .systemPurple
            } else if token == "}" && depth > 0 {
                depth -= 1
                color = .systemPurple
            } else if depth == 0 {
                if token == "\"" {
                    quoted.toggle()
                    color = .systemPurple
                } else if !quoted {
                    switch token {
                    case "}", ")": part = .outside; color = .systemPurple
                    case ",": part = .field; color = .systemPurple
                    case "=": part = .value; color = .systemPurple
                    case "#": color = .systemPurple
                    default:
                        if part == .key { color = .systemPink }
                        if part == .field { color = .systemBlue }
                    }
                }
            }
            layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: span)
        }
    }
}
