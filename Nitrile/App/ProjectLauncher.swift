import SwiftUI

@MainActor
func openProject(_ root: URL, openDocument: OpenDocumentAction, newDocument: NewDocumentAction) async throws {
    let source = try await Task.detached {
        _ = try ProjectConfig.read(root)
        return try ProjectConfig.source(in: root)
    }.value
    if let source {
        try await openDocument(at: source)
    } else {
        newDocument(Manuscript(project: root))
    }
    ProjectHistory.record(root)
}

struct ProjectLauncher: ViewModifier {
    @Binding var request: ProjectRequest?
    var didOpen: () -> Void = {}
    @Environment(\.openDocument) private var openDocument
    @Environment(\.newDocument) private var newDocument
    @State private var setup: ProjectRequest?

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.id, initial: true) {
                guard let pending = request else { return }
                request = nil
                if !pending.new && !FileManager.default.fileExists(atPath: pending.root.path) {
                    NSAlert(error: CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: pending.root.path])).runModal()
                } else if pending.new || !FileManager.default.fileExists(atPath: pending.root.appendingPathComponent("Nitrile").path) {
                    setup = pending
                } else {
                    launch(pending.root)
                }
            }
            .sheet(item: $setup) { pending in
                FormulaPicker(project: pending) {
                    setup = nil
                    launch(pending.root)
                }
            }
    }

    private func launch(_ root: URL) {
        Task { @MainActor in
            do {
                try await openProject(root, openDocument: openDocument, newDocument: newDocument)
                didOpen()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
