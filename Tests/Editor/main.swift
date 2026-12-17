import SwiftUI

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 350),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let original = "🌙 \\section{Test} \\% % comment\n$x^2$"
    var source = original
    let suite = "dev.nitrile.editor-tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let selection = SourceSelection()
    let host = NSHostingView(rootView: SourceEditor(text: Binding(get: { source }, set: { source = $0 }),
                                                    selection: selection).defaultAppStorage(defaults))
    window.contentView = host
    window.orderBack(nil)
    func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1)) }
    for mode in [NSAppearance.Name.aqua, .darkAqua] {
        window.appearance = NSAppearance(named: mode)
        settle()
        let view = selection.view as! SourceTextView
        precondition(view.enclosingScrollView?.verticalRulerView is LineRuler)
        let problem = Problem(line: 2, start: 1, end: 2, message: "Test")
        view.updateMarks([problem])
        view.jump(to: problem)
        precondition((source as NSString).substring(with: view.selectedRange()) == "x")
        precondition(view.marks.count == 1)
        view.updateMarks([])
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
        let range = view.selectedRange()
        func sourceFont() -> NSFont? {
            view.textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
        }
        precondition(sourceFont()?.pointSize == 12)
        defaults.set("Menlo", forKey: EditorFont.familyKey)
        settle()
        precondition(sourceFont()?.familyName == "Menlo")
        for size in [20, 48, 8, 12] {
            defaults.set(size, forKey: EditorFont.key)
            settle()
            precondition(sourceFont()?.pointSize == CGFloat(size) && sourceFont()?.familyName == "Menlo")
            precondition(view.selectedRange() == range && source == original)
            precondition(color("section") == .systemBlue)
        }
        defaults.removeObject(forKey: EditorFont.familyKey)
        settle()
        precondition(sourceFont() == NSFont.monospacedSystemFont(ofSize: 12, weight: .regular))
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
    source = "@article{smith,\n title = {A {nested},\n 🌙 value},\n year = \"2026\"\n}\n% note"
    let bib = SourceSelection()
    window.contentView = NSHostingView(rootView: SourceEditor(
        text: Binding(get: { source }, set: { source = $0 }), selection: bib,
        file: URL(fileURLWithPath: "/tmp/refs.BIB")))
    settle()
    let editor = bib.view!
    func bibColor(_ token: String) -> NSColor? {
        let index = (source as NSString).range(of: token).location
        return editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: index,
                                                        effectiveRange: nil) as? NSColor
    }
    for mode in [NSAppearance.Name.aqua, .darkAqua] {
        window.appearance = NSAppearance(named: mode)
        settle()
        precondition(bibColor("@article") == .systemIndigo && bibColor("smith") == .systemPink)
        precondition(bibColor("title") == .systemBlue && bibColor("=") == .systemPurple)
        precondition(bibColor("value") == .systemGreen && bibColor("2026") == .systemGreen)
        precondition(bibColor("note") == .secondaryLabelColor)
    }
    editor.insertText("new", replacementRange: (source as NSString).range(of: "nested"))
    settle()
    precondition(bibColor("new") == .systemGreen && bibColor("year") == .systemBlue)
    print("BibTeX highlighting passed")
    let historical = SourceSelection()
    window.contentView = NSHostingView(rootView: SourceEditor(text: .constant(original),
                                                              selection: historical, readOnly: true))
    settle()
    let snapshot = historical.view as! SourceTextView
    precondition(!snapshot.isEditable && snapshot.isSelectable && !snapshot.allowsUndo)
    precondition(snapshot.enclosingScrollView?.verticalRulerView is LineRuler)
    precondition(snapshot.string == original)
    print("Read-only snapshot passed")
}
