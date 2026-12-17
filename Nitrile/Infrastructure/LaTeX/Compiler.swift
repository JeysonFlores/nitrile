import Foundation

struct BuildResult {
    let pdf: Data?
    let log: String
    var problems: [Problem] = []
}

enum Compiler {
    private enum Backend: String {
        case pdflatex, latexmk
    }

    #if NITRILE_LATEXMK
    private static let preferred = Backend.latexmk
    static let readyMessage = String(localized: "Press ⌘R to compile with latexmk.")
    #else
    private static let preferred = Backend.pdflatex
    static let readyMessage = String(localized: "Press ⌘R to compile with pdfLaTeX.")
    #endif

    static func render(_ source: String, file: URL?) throws -> BuildResult {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let input = folder.appendingPathComponent("document.tex")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let path = "/Library/TeX/texbin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        func executable(_ backend: Backend) -> URL? {
            path.split(separator: ":").map { URL(fileURLWithPath: "\($0)/\(backend.rawValue)") }
                .first { fm.isExecutableFile(atPath: $0.path) }
        }
        var backend = preferred
        var log = ""
        if backend == .latexmk && executable(.latexmk) == nil {
            log = String(localized: "latexmk was not found. Falling back to two pdfLaTeX passes.") + "\n"
            backend = .pdflatex
        }
        guard let engine = executable(backend) else {
            return BuildResult(pdf: nil, log: log + String(localized: "Install MacTeX or BasicTeX to use pdfLaTeX."))
        }
        // Project and user latexmkrc files are executable Perl. Never load them automatically.
        let options = backend == .latexmk ? ["-norc", "-pdf"] : []
        var problems: [Problem] = []
        for pass in 1...(backend == .latexmk ? 1 : 2) {
            let task = Process()
            task.executableURL = engine
            task.currentDirectoryURL = file?.deletingLastPathComponent() ?? folder
            task.environment = ProcessInfo.processInfo.environment.merging(["PATH": path, "max_print_line": "10000"]) { _, new in new }
            task.arguments = options + ["-no-shell-escape", "-interaction=nonstopmode", "-file-line-error",
                              "-halt-on-error", "-output-directory=\(folder.path)", input.path]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            try task.run()
            let timeout = DispatchWorkItem {
                guard task.isRunning else { return }
                // latexmk may be waiting on a child which also holds the log pipe open.
                let pid = task.processIdentifier
                if getpgid(pid) == pid { killpg(pid, SIGTERM) } else { task.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timeout)
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            timeout.cancel()
            let output = String(decoding: data, as: UTF8.self)
            let label = backend == .latexmk ? "latexmk" : String(localized: "pdfLaTeX · Pass \(pass)")
            log += label + "\n" + output.suffix(100_000)
            // Ignore first-pass warnings that resolve on the second pass.
            let transcript = folder.appendingPathComponent("document.log")
            let finalPass = backend == .latexmk ? try? Data(contentsOf: transcript) : nil
            let diagnostics = finalPass.map { String(decoding: $0, as: UTF8.self) } ?? output
            problems = CompilerDiagnostics.parse(diagnostics, input: input, file: file, source: source)
            if task.terminationStatus != 0 {
                if !problems.contains(where: { !$0.warning }) {
                    let message = output.components(separatedBy: "\n").first { $0.hasPrefix("! ") }
                    problems.append(Problem(file: file, message: message ?? String(localized: "Compilation failed. See Build log."),
                                            origin: label))
                }
                return BuildResult(pdf: nil, log: log, problems: problems)
            }
        }
        return BuildResult(pdf: try Data(contentsOf: folder.appendingPathComponent("document.pdf")), log: log, problems: problems)
    }
}
