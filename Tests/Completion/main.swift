import SwiftUI

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let selection = SourceSelection()
    var text = ""
    var problems: [Problem] = []
    let host = NSHostingView(rootView: SourceEditor(
        text: Binding(get: { text }, set: { text = $0 }), selection: selection, live: { problems = $0 }))
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
    let view = selection.view!
    window.makeFirstResponder(view)
    view.insertText("\\fra", replacementRange: view.selectedRange())
    let missing = CommandLine.arguments.contains("--missing")
    let limit = Date(timeIntervalSinceNow: missing ? 0.5 : 5)
    while window.childWindows?.isEmpty != false && Date() < limit {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    if missing {
        precondition(window.childWindows?.isEmpty != false && text == "\\fra")
        print("Missing helper fallback passed")
    } else {
        precondition(window.childWindows?.isEmpty == false, "No suggestions")
        view.doCommand(by: #selector(NSResponder.insertTab(_:)))
        precondition(text == "\\frac{}", "Expected completion, got \(text)")
        precondition(view.selectedRange() == NSRange(location: 6, length: 0))
        precondition(window.childWindows?.isEmpty != false)
        view.undoManager?.undo()
        precondition(text == "\\fra", "Undo produced [\(text)]")
        view.insertText("{}", replacementRange: NSRange(location: 4, length: 0))
        precondition(text == "\\fra{}")
        view.setSelectedRange(NSRange(location: 4, length: 0))
        view.doCommand(by: #selector(NSTextView.complete(_:)))
        let deadline = Date(timeIntervalSinceNow: 5)
        while window.childWindows?.isEmpty != false && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        precondition(window.childWindows?.isEmpty == false, "No suggestions before braces")
        view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        precondition(text == "\\frac{}", "Existing braces duplicated: \(text)")
        view.insertText("x", replacementRange: view.selectedRange())
        precondition(text == "\\frac{x}")
        view.insertText("\\begin", replacementRange: NSRange(location: 0, length: text.utf16.count))
        let timeout = Date(timeIntervalSinceNow: 5)
        while window.childWindows?.isEmpty != false && Date() < timeout {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        view.doCommand(by: #selector(NSResponder.insertTab(_:)))
        precondition(text == "\\begin{}", "Expected exact command completion, got \(text)")
        precondition(view.selectedRange() == NSRange(location: 7, length: 0))
        for (name, invalid) in [("enumerate", true), ("itemize", false)] {
            let input = "\\begin{itemize}\n\\end{\(name)}\n"
            view.insertText(input, replacementRange: NSRange(location: 0, length: text.utf16.count))
            let limit = Date(timeIntervalSinceNow: 5)
            while problems.isEmpty == invalid && Date() < limit {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            precondition(problems.isEmpty != invalid, "Live reports did not update")
        }
        print("Live diagnostics reported and cleared")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        text = ""
        host.rootView = SourceEditor(text: Binding(get: { text }, set: { text = $0 }),
                                     selection: selection, file: root.appendingPathComponent("refs.bib"),
                                     live: { problems = $0 })
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let bib = selection.view!
        window.makeFirstResponder(bib)
        func acceptBib(_ prefix: String, expected: String) {
            bib.insertText(prefix, replacementRange: NSRange(location: 0, length: text.utf16.count))
            let deadline = Date(timeIntervalSinceNow: 5)
            while window.childWindows?.isEmpty != false && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            bib.doCommand(by: #selector(NSResponder.insertTab(_:)))
            precondition(text == expected, "Got \(text) for \(prefix)")
            precondition(bib.selectedRange().location == expected.utf16.count - 1)
        }
        acceptBib("@art", expected: "@article{}")
        acceptBib("@article{key,\n  tit", expected: "@article{key,\n  title = {}")
        bib.undoManager?.undo()
        precondition(text == "@article{key,\n  tit")
        let existing = "@article{key, tit = {Keep me}}"
        bib.insertText(existing, replacementRange: NSRange(location: 0, length: text.utf16.count))
        bib.setSelectedRange(NSRange(location: (existing as NSString).range(of: "tit").upperBound, length: 0))
        bib.doCommand(by: #selector(NSTextView.complete(_:)))
        let fieldDeadline = Date(timeIntervalSinceNow: 5)
        while window.childWindows?.isEmpty != false && Date() < fieldDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        bib.doCommand(by: #selector(NSResponder.insertTab(_:)))
        precondition(text == "@article{key, title = {Keep me}}", "Existing assignment changed: \(text)")
        precondition(bib.selectedRange().location == (text as NSString).range(of: "Keep").location)
        for (input, invalid) in [("@article{key, title = }", true), ("@article{key, title = {Test}}", false)] {
            bib.insertText(input, replacementRange: NSRange(location: 0, length: text.utf16.count))
            let deadline = Date(timeIntervalSinceNow: 5)
            while problems.isEmpty == invalid && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            precondition(problems.isEmpty != invalid, "BibTeX reports did not update")
        }
        print("BibTeX completions, undo and diagnostics passed")
        print("Exact matches, Tab, Return, cursor placement, existing braces and undo passed")
    }
    window.contentView = nil
}
