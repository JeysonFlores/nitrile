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
        print("Exact matches, Tab, Return, cursor placement, existing braces and undo passed")
    }
    window.contentView = nil
}
