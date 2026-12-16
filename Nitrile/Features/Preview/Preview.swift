import SwiftUI
import PDFKit

struct Preview: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFView {
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = false
        view.pageShadowsEnabled = false
        view.backgroundColor = .white
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {}
}

extension PDFView {
    func displayPreview(_ data: Data) -> Bool {
        guard let output = PDFDocument(data: data), output.pageCount > 0 else { return false }
        let page = currentPage?.pageRef?.pageNumber ?? 1
        document = output
        if let target = output.page(at: min(page, output.pageCount) - 1) { go(to: target) }
        return true
    }
}
