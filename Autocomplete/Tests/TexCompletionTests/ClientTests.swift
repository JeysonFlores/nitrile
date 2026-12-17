import XCTest
@testable import TexCompletion

final class ClientTests: XCTestCase {
    func testLiveDiagnostics() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["TEXLAB"])
        let broken = "\\begin{itemize}\n\\end{enumerate}\n"
        let fixed = "\\begin{itemize}\n\\end{itemize}\n"
        let mark = expectation(description: "Mismatched environment reported")
        let clear = expectation(description: "Corrected document cleared")
        let client = Client(executable: URL(fileURLWithPath: path), file: nil) { text, issues in
            if text == broken, let issue = issues.first, issue.line == 1, issue.start == 7,
               !issue.warning, issue.message.contains("Mismatched") { mark.fulfill() }
            if text == fixed && issues.isEmpty { clear.fulfill() }
        }
        try await client.synchronize(text: broken)
        await fulfillment(of: [mark], timeout: 5)
        try await client.synchronize(text: fixed)
        await fulfillment(of: [clear], timeout: 5)
        await client.stop()
    }

    func testLinkedBibliography() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["TEXLAB"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try "@article{smith2025, title={Example}}".write(to: root.appendingPathComponent("refs.bib"),
                                                       atomically: true, encoding: .utf8)
        let client = Client(executable: URL(fileURLWithPath: path), file: root.appendingPathComponent("main.tex"))
        defer { Task { await client.stop() } }
        let source = #"\bibliography{refs}\cite{sm"#
        let results = try await client.suggestions(text: source, caret: source.utf16.count)
        XCTAssertEqual(results.first?.text, "smith2025")
        XCTAssertEqual(results.first?.kind, .plain)
    }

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
