import SwiftUI

// Leave primary clicks to the SwiftUI row, including its keyboard and accessibility actions.
struct ExplorerSecondaryClick: NSViewRepresentable {
    let directory: Bool
    let expanded: Bool
    let run: (ExplorerMenu.Action) -> Void

    func makeNSView(context: Context) -> MenuView { MenuView() }
    func updateNSView(_ view: MenuView, context: Context) { view.actions = self }

    final class MenuView: NSView {
        var actions: ExplorerSecondaryClick?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let actions else { return nil }
            let menu = NSMenu()
            for action in ExplorerMenu.Action.options(directory: actions.directory) {
                if !menu.items.isEmpty && [.cut, .createFolder, .copyPath, .rename, .reveal].contains(action) {
                    menu.addItem(.separator())
                }
                let title = action.title(directory: actions.directory, expanded: actions.expanded)
                let item = menu.addItem(withTitle: title, action: #selector(choose), keyEquivalent: "")
                item.target = self
                item.tag = action.rawValue
            }
            return menu
        }

        @objc private func choose(_ sender: NSMenuItem) {
            if let action = ExplorerMenu.Action(rawValue: sender.tag) { actions?.run(action) }
        }
    }
}
