import Foundation
let sample = try String(contentsOfFile: "Nitrile/App.swift", encoding: .utf8)
    .components(separatedBy: "#\"\"\"\n")[1].components(separatedBy: "\"\"\"#")[0]
let result = try Compiler.render(sample, file: nil)
precondition(result.pdf?.starts(with: Data("%PDF".utf8)) == true, result.log)
let broken = try Compiler.render("\\undefinedcommand", file: nil)
precondition(broken.pdf == nil && broken.log.contains("Undefined control sequence"))
print("PDF and error checks passed")
