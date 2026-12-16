import Foundation

struct BuildResult {
    let pdf: Data?
    let log: String
    var problems: [Problem] = []
}

enum Compiler {
    static func render(_ source: String, file: URL?) throws -> BuildResult {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let input = folder.appendingPathComponent("document.tex")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let path = "/Library/TeX/texbin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        guard let engine = path.split(separator: ":").map({ "\($0)/pdflatex" })
            .first(where: fm.isExecutableFile(atPath:)) else {
            return BuildResult(pdf: nil, log: String(localized: "Install MacTeX or BasicTeX to use pdfLaTeX."))
        }
        var log = ""
        var problems: [Problem] = []
        for pass in 1...2 {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: engine)
            task.currentDirectoryURL = file?.deletingLastPathComponent() ?? folder
            task.environment = ProcessInfo.processInfo.environment.merging(["PATH": path, "max_print_line": "10000"]) { _, new in new }
            task.arguments = ["-no-shell-escape", "-interaction=nonstopmode", "-file-line-error",
                              "-halt-on-error", "-output-directory=\(folder.path)", input.path]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            try task.run()
            let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            timeout.cancel()
            let output = String(decoding: data, as: UTF8.self)
            log += String(localized: "pdfLaTeX · Pass \(pass)") + "\n" + output.suffix(100_000)
            // Ignore first-pass warnings that resolve on the second pass.
            problems = CompilerDiagnostics.parse(output, input: input, file: file, source: source)
            if task.terminationStatus != 0 {
                if !problems.contains(where: { !$0.warning }) {
                    let message = output.components(separatedBy: "\n").first { $0.hasPrefix("! ") }
                    problems.append(Problem(file: file, message: message ?? String(localized: "Compilation failed. See Build log.")))
                }
                return BuildResult(pdf: nil, log: log, problems: problems)
            }
        }
        return BuildResult(pdf: try Data(contentsOf: folder.appendingPathComponent("document.pdf")), log: log, problems: problems)
    }
}
