import AppKit

#if NITRILE_AUTOCOMPLETE
import TexCompletion
extension CompletionController: EditorCompletionProvider {
    func reportIssues(_ receive: @escaping ([Problem]) -> Void) {
        diagnostics = { issues in
            receive(issues.map {
                Problem(line: $0.line, start: $0.start, end: $0.end, message: $0.message,
                        warning: $0.warning, origin: "TexLab")
            })
        }
    }
}
#endif

@MainActor
func makeCompletionProvider() -> EditorCompletionProvider? {
    #if NITRILE_AUTOCOMPLETE
    return CompletionController()
    #else
    return nil
    #endif
}
