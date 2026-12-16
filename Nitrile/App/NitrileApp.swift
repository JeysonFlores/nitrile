import SwiftUI

@main
struct NitrileApp: App {
    @NSApplicationDelegateAdaptor(LaunchDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openDocument) private var openDocument
    @Environment(\.newDocument) private var newDocument

    var body: some Scene {
        // Both scenes start suppressed, so provide their actions before the launch callback.
        delegate.actions = .init(welcome: openWindow, open: openDocument, create: newDocument)
        return scenes
    }

    @SceneBuilder private var scenes: some Scene {
        Window("Welcome to Nitrile", id: "welcome") {
            Welcome()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commands { ProjectCommands() }

        DocumentGroup(newDocument: Manuscript()) { file in
            Workspace(document: file.$document, file: file.fileURL)
        }.defaultSize(width: 1240, height: 820)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            TabView {
                EditorSettings()
                    .tabItem { Label("Editor", systemImage: "textformat.size") }
            }
            .frame(width: 440, height: 280)
        }
    }
}
