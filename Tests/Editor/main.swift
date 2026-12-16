import SwiftUI

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 350),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let original = "🌙 \\section{Test} \\% % comment\n$x^2$"
    var source = original
    let selection = SourceSelection()
    let host = NSHostingView(rootView: SourceEditor(text: Binding(get: { source }, set: { source = $0 }),
                                                    selection: selection))
    window.contentView = host
    window.orderBack(nil)
    func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1)) }
    for mode in [NSAppearance.Name.aqua, .darkAqua] {
        window.appearance = NSAppearance(named: mode)
        settle()
        let view = selection.view!
        func color(_ token: String) -> NSColor? {
            let index = (source as NSString).range(of: token).location
            return view.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: index,
                                                           effectiveRange: nil) as? NSColor
        }
        precondition(color("\\section") == .systemBlue)
        precondition(color("\\%") == .systemBlue)
        precondition(color("comment") == .secondaryLabelColor)
        precondition(color("^") == .systemPink)
        view.setSelectedRange((source as NSString).range(of: "Test"))
        selection.insert("\\alpha")
        settle()
        precondition(source.contains("{\\alpha}") && color("\\alpha") == .systemBlue)
        view.undoManager!.undo()
        settle()
        precondition(source == original)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("%", replacementRange: view.selectedRange())
        settle()
        precondition(color("\\section") == .secondaryLabelColor)
        view.undoManager!.undo()
        settle()
        precondition(source == original && color("\\section") == .systemBlue)
        print(mode, "passed")
    }
}
