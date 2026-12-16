import SwiftUI

private struct CloseProjectKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var closeProject: (() -> Void)? {
        get { self[CloseProjectKey.self] }
        set { self[CloseProjectKey.self] = newValue }
    }
}

struct ProjectCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.closeProject) private var closeProject
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Welcome to Nitrile") { openWindow(id: "welcome") }
            Button("Close Project") { closeProject?() }.disabled(closeProject == nil)
        }
    }
}
