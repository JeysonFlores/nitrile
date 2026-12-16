import SwiftUI

@MainActor
final class LaunchDelegate: NSObject, NSApplicationDelegate {
    struct Actions {
        let welcome: OpenWindowAction
        let open: OpenDocumentAction
        let create: NewDocumentAction
    }
    var actions: Actions?
    private var restoring = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if flag || sender.windows.contains(where: \.isMiniaturized) || !NSDocumentController.shared.documents.isEmpty {
            actions?.welcome(id: "welcome")
        } else {
            // A Dock reopen can arrive while the last window is closing.
            Task { await start() }
        }
        return false
    }

    private func start() async {
        guard let actions, !restoring else { return }
        restoring = true
        defer { restoring = false }
        if let identifier = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: {
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
           }) {
            actions.welcome(id: "welcome")
            return
        }

        let active = ActiveProjects()
        var opened = false
        for root in await active.existingRoots() {
            do {
                try await openProject(root, openDocument: actions.open, newDocument: actions.create)
                opened = true
            } catch {
                if !FileManager.default.fileExists(atPath: root.appendingPathComponent("Nitrile").path) {
                    active.remove(root)
                } else {
                    NSAlert(error: error).runModal()
                }
            }
        }
        if !opened && NSDocumentController.shared.documents.isEmpty {
            actions.welcome(id: "welcome")
        }
    }
}
