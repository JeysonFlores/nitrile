import AppKit

extension Problem {
    var color: NSColor { warning ? .systemOrange : .systemRed }
}

final class SourceTextView: NSTextView, NSViewToolTipOwner {
    private(set) var lines = SourceLines("")
    private(set) var marks: [(problem: Problem, range: NSRange)] = []
    private var displayed: [Problem] = []

    func refreshLines() {
        lines = SourceLines(string)
        updateMarks([])
        refreshGutter()
    }

    func refreshGutter() {
        guard let ruler = enclosingScrollView?.verticalRulerView as? LineRuler else { return }
        let digits = CGFloat(String(lines.starts.count).count)
        ruler.ruleThickness = max(39, 21 + ceil(digits * ("0" as NSString).size(withAttributes: [.font: ruler.numberFont]).width))
        ruler.needsDisplay = true
    }

    func updateMarks(_ issues: [Problem]) {
        guard issues != displayed else { return }
        displayed = issues
        let text = string as NSString
        marks = issues.compactMap { problem in
            lines.range(for: problem, in: text).map { (problem, $0) }
        }
        removeAllToolTips()
        if !marks.isEmpty { addToolTip(bounds, owner: self, userData: nil) }
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag,
                       point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        let offset = characterIndexForInsertion(at: point)
        let line = lines.index(at: offset) + 1
        return marks.filter { $0.problem.line == line }.map { $0.problem.message }.joined(separator: "\n")
    }

    func jump(to problem: Problem) {
        guard let range = lines.range(for: problem, in: string as NSString) else { return }
        window?.makeFirstResponder(self)
        setSelectedRange(range)
        scrollRangeToVisible(range)
        showFindIndicator(for: range)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !marks.isEmpty, let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let visible = layoutManager.glyphRange(forBoundingRect: dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y),
                                                in: textContainer)
        for (problem, range) in marks where range.length > 0 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard NSIntersectionRange(glyphs, visible).length > 0 else { continue }
            layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer) { rect, _ in
                let box = rect.offsetBy(dx: origin.x, dy: origin.y)
                problem.color.withAlphaComponent(0.09).setFill()
                NSBezierPath(rect: box).fill()
                let path = NSBezierPath()
                var x = box.minX
                let y = box.maxY - 2
                path.move(to: NSPoint(x: x, y: y))
                var delta: CGFloat = 1
                while x < box.maxX {
                    x = min(x + 2, box.maxX)
                    path.line(to: NSPoint(x: x, y: y + delta))
                    delta = -delta
                }
                problem.color.setStroke()
                path.lineWidth = 1.2
                path.stroke()
            }
        }
    }
}

final class LineRuler: NSRulerView {
    override var isFlipped: Bool { true }
    var numberFont: NSFont {
        let size = (clientView as? NSTextView)?.font?.pointSize ?? 12
        return .monospacedDigitSystemFont(ofSize: max(9, size * 0.85), weight: .regular)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let view = clientView as? SourceTextView, let manager = view.layoutManager,
              let container = view.textContainer else { return }
        NSColor.textBackgroundColor.setFill()
        bounds.intersection(dirtyRect).fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()
        let origin = view.textContainerOrigin
        let visible = manager.glyphRange(forBoundingRect: view.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y),
                                        in: container)
        let chars = manager.characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        let font = numberFont
        let active = view.lines.index(at: view.selectedRange().location)
        for index in view.lines.index(at: chars.location)..<view.lines.starts.count {
            let start = view.lines.starts[index]
            if start > NSMaxRange(chars) { break }
            let rect: NSRect
            if start == view.lines.length {
                rect = manager.extraLineFragmentRect
            } else {
                let glyph = manager.glyphIndexForCharacter(at: start)
                rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let y = convert(NSPoint(x: 0, y: origin.y + rect.midY), from: view).y
            let issue = view.marks.first { $0.problem.line == index + 1 }?.problem
            let ink = issue?.color ?? (index == active ? NSColor.labelColor : .secondaryLabelColor)
            let label = NSAttributedString(string: String(index + 1), attributes: [.font: font, .foregroundColor: ink])
            let size = label.size()
            label.draw(at: NSPoint(x: bounds.width - size.width - 8, y: round(y - size.height / 2)))
            if let issue {
                issue.color.setFill()
                NSBezierPath(ovalIn: NSRect(x: 4, y: y - 3, width: 6, height: 6)).fill()
            }
        }
    }
}
