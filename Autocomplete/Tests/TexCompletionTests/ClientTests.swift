import XCTest
@testable import TexCompletion

final class ClientTests: XCTestCase {
    func testTexLab() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["TEXLAB"])
        let client = Client(executable: URL(fileURLWithPath: path), file: nil)
        defer { Task { await client.stop() } }
        for prefix in ["\\begi", "\\begin"] {
            let results = try await client.suggestions(text: prefix, caret: prefix.utf16.count)
            XCTAssertEqual(results.first?.text, "begin")
        }
        for (source, replacement, expected) in [
            ("\\fra", "frac", "\\frac"),
            ("\\begin{ite", "itemize", "\\begin{itemize"),
            ("\\label{test}\n\\ref{te", "test", "\\label{test}\n\\ref{test"),
            ("🌙 \\sec", "section", "🌙 \\section")
        ] {
            let results = try await client.suggestions(text: source, caret: source.utf16.count)
            let match = try XCTUnwrap(results.first { $0.text == replacement }, "No match for \(source): \(results.prefix(3))")
            let edited = (source as NSString).replacingCharacters(in: match.range, with: match.text)
            XCTAssertEqual(edited, expected)
        }
    }
}
