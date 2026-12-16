import SwiftUI
import UniformTypeIdentifiers

struct Manuscript: FileDocument {
    static let latex = UTType(importedAs: "dev.nitrile.latex-source", conformingTo: .plainText)
    static let readableContentTypes = [latex, .utf8PlainText]

    // UTF-8 plain text has no preferred extension, so AppKit keeps the original filename.
    static func contentType(for url: URL) -> UTType {
        ["tex", "latex"].contains(url.pathExtension.lowercased()) ? latex : .utf8PlainText
    }
    var source = String(localized: #"""
    \documentclass[11pt]{article}
    \usepackage{amsmath,amssymb,graphicx}
    \usepackage[margin=1in]{geometry}

    \title{The Gaussian Integral}
    \author{Analysis Notes}
    \date{}

    \begin{document}
    \maketitle

    \section{A classic result}
    The area under the Gaussian curve is
    \[
        I = \int_{-\infty}^{\infty} e^{-x^2}\,dx
          = \sqrt{\pi}.
    \]

    \section{Proof}
    Squaring the integral and switching to polar
    coordinates gives
    \begin{align*}
        I^2 &= \int_0^{2\pi}\int_0^\infty
               e^{-r^2} r\,dr\,d\theta \\
            &= 2\pi \cdot \frac{1}{2} = \pi.
    \end{align*}
    Since the integrand is positive, $I>0$.

    \end{document}
    """#, comment: "Sample LaTeX document. Translate the prose and keep the LaTeX commands intact.")
    var project: URL?
    init() {}
    init(project: URL) {
        self.project = project
        source = ""
    }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents,
              let string = String(data: bytes, encoding: .utf8)
        else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        source = string
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(source.utf8))
    }
}
