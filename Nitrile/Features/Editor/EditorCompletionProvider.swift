import AppKit

@MainActor
protocol EditorCompletionProvider: AnyObject {
    func setFile(_ url: URL?)
    func synchronize(_ text: String)
    func reportIssues(_ receive: @escaping ([Problem]) -> Void)
    func changed(_ view: NSTextView, manual: Bool)
    func selectionChanged(_ view: NSTextView)
    func handle(_ command: Selector, in view: NSTextView) -> Bool
    func dismiss()
    func stop()
}
