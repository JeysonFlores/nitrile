import SwiftUI
import class SwiftTerm.LocalProcessTerminalView

struct Shell: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    let directory: URL
    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 160))
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.startProcess(executable: "/bin/zsh", args: ["-l"], currentDirectory: directory.path)
        return view
    }
    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        // SwiftTerm caches RGB values, so resolve the dynamic color on appearance changes.
        let resolved = Color.panelBackground.resolve(in: context.environment)
        let background = NSColor(cgColor: resolved.cgColor)?.usingColorSpace(.sRGB) ?? .textBackgroundColor
        let foreground: NSColor = colorScheme == .dark ? .white : .black
        guard view.nativeBackgroundColor != background || view.nativeForegroundColor != foreground else { return }
        view.nativeBackgroundColor = background
        view.nativeForegroundColor = foreground
        view.caretColor = foreground
        view.caretTextColor = background
        view.layer?.backgroundColor = background.cgColor
        view.needsDisplay = true
    }
    static func dismantleNSView(_ view: LocalProcessTerminalView, coordinator: ()) {
        view.terminate()
    }
}
