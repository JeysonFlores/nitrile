import Foundation
let sample = try String(contentsOfFile: "Nitrile/Infrastructure/Documents/Manuscript.swift", encoding: .utf8)
    .components(separatedBy: "#\"\"\"\n")[1].components(separatedBy: "\"\"\"#")[0]
let result = try Compiler.render(sample, file: nil)
precondition(result.pdf?.starts(with: Data("%PDF".utf8)) == true, result.log)
let broken = try Compiler.render("\\undefinedcommand", file: nil)
precondition(broken.pdf == nil && broken.log.contains("Undefined control sequence"))
print("PDF and error checks passed")

let source = "\\documentclass{article}\n\\begin{document}\nHello \\badcommand here\n\\end{document}"
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let file = dir.appendingPathComponent("main.tex")
let invalid = try Compiler.render(source, file: file)
let issue = invalid.problems.first!
precondition(issue.line == 3 && issue.belongs(to: file) && !issue.warning, invalid.log)
precondition(issue.command == "\\badcommand")
let range = SourceLines(source).range(for: issue, in: source as NSString)!
precondition((source as NSString).substring(with: range) == "\\badcommand", invalid.log)
let warning = try Compiler.render(source.replacingOccurrences(of: "\\badcommand", with: "\\ref{missing}"), file: file)
precondition(warning.pdf != nil && warning.problems.contains { $0.line == 3 && $0.warning }, warning.log)
let child = dir.appendingPathComponent("chapter.tex")
try "Text\n\\unknowncommand".write(to: child, atomically: true, encoding: .utf8)
let included = try Compiler.render(source.replacingOccurrences(of: "\\badcommand", with: "\\input{chapter}"), file: file)
precondition(included.problems.first?.line == 2 && included.problems.first?.belongs(to: child) == true, included.log)
precondition(SourceLines("🌙\r\nx\n").starts == [0, 4, 6])
print("Compiler locations, warnings, included files and UTF-16 lines passed")

#if NITRILE_LATEXMK
precondition(result.log.hasPrefix("latexmk\n"), "Install latexmk to run the backend tests")
let project = dir.appendingPathComponent("project with spaces")
try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
let main = project.appendingPathComponent("main.tex")
try "@article{smith, author={Smith}, title={Example}, journal={Test}, year={2026}}"
    .write(to: project.appendingPathComponent("refs.bib"), atomically: true, encoding: .utf8)
try "die 'unexpected rc execution';".write(to: project.appendingPathComponent(".latexmkrc"),
                                          atomically: true, encoding: .utf8)
let indexed = try Compiler.render(#"""
\documentclass{article}
\usepackage{makeidx}
\makeindex
\begin{document}
Sample\index{Sample}
\printindex
\end{document}
"""#, file: main)
precondition(indexed.pdf != nil && indexed.log.contains("Running 'makeindex"), indexed.log)
print("MakeIndex passed")
for processor in ["bibtex", "biber"] {
    let preamble = processor == "biber" ? #"\usepackage[backend=biber]{biblatex}\addbibresource{refs.bib}"# : ""
    let bibliography = processor == "biber" ? #"\printbibliography"# : #"\bibliographystyle{plain}\bibliography{refs}"#
    let citation = """
    \\documentclass{article}
    \(preamble)
    \\begin{document}
    \\cite{smith}
    \(bibliography)
    \\end{document}
    """
    let compiled = try Compiler.render(citation, file: main)
    precondition(compiled.pdf != nil && compiled.log.contains("Running '\(processor)"), compiled.log)
    precondition(!compiled.problems.contains { $0.message.contains("undefined") }, compiled.log)
    let files = try FileManager.default.contentsOfDirectory(atPath: project.path)
    precondition(Set(files) == [".latexmkrc", "refs.bib"], "Unexpected output files: \(files)")
    print("\(processor) passed")
}
#else
precondition(result.log.contains("pdfLaTeX · Pass 2"))
#endif
