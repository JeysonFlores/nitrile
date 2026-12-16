import Foundation

struct BuildResult {
    let pdf: Data?
    let log: String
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
            return BuildResult(pdf: nil, log: "Install MacTeX or BasicTeX to use pdfLaTeX.")
        }
        var log = ""
        for pass in 1...2 {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: engine)
            task.currentDirectoryURL = file?.deletingLastPathComponent() ?? folder
            task.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { _, new in new }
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
            log += "pdfLaTeX · Pass \(pass)\n" + String(decoding: data.suffix(100_000), as: UTF8.self)
            if task.terminationStatus != 0 { return BuildResult(pdf: nil, log: log) }
        }
        return BuildResult(pdf: try Data(contentsOf: folder.appendingPathComponent("document.pdf")), log: log)
    }
}
