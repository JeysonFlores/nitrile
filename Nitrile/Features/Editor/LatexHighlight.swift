import AppKit

enum LatexHighlight {
    // Consume escaped characters before identifying comments and math delimiters.
    private static let tokens = try! NSRegularExpression(
        pattern: #"(\\(?:begin|end)\{[^{}\r\n%]*\})|(\\(?:\[|\]|\(|\))|\$+|[_^&])|(\\(?:[a-zA-Z@]+\*?|.))|(%[^\r\n]*)|([{}\[\]])"#
    )
    private static let palette: [NSColor] = [
        .systemIndigo, .systemPink, .systemBlue, .secondaryLabelColor, .systemPurple
    ]

    @MainActor
    static func apply(to view: NSTextView, edit: NSRange? = nil) {
        guard let layout = view.layoutManager else { return }
        let source = view.string
        let string = source as NSString
        let range: NSRange
        if let edit, NSMaxRange(edit) <= string.length {
            range = string.lineRange(for: edit)
        } else {
            range = NSRange(location: 0, length: string.length)
        }
        guard range.length > 0 else { return }
        // Temporary attributes never enter the .tex file or the undo stack.
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        tokens.enumerateMatches(in: source, range: range) { match, _, _ in
            guard let match else { return }
            for index in palette.indices where match.range(at: index + 1).location != NSNotFound {
                layout.addTemporaryAttribute(.foregroundColor, value: palette[index],
                                             forCharacterRange: match.range)
                break
            }
        }
    }
}
