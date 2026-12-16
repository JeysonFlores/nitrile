import AppKit

@MainActor
final class ProjectCloser: NSObject {
    var completion: (() -> Void)?

    func close(_ document: NSDocument, completion: @escaping () -> Void) {
        self.completion = completion
        document.canClose(withDelegate: self, shouldClose: #selector(decided), contextInfo: nil)
    }

    @objc private func decided(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        defer { completion = nil }
        guard shouldClose else { return }
        document.close()
        completion?()
    }
}
