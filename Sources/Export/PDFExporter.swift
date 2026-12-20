import UIKit

enum PDFExporterError: Error {
    case noPages
}

/// Schrijft een pdf pagina per pagina: er staat nooit meer dan één pagina tegelijk in het geheugen.
enum PDFExporter {
    /// Paginabreedte in punten (A4 = 595 pt breed). De hoogte volgt de verhouding van de scan.
    static let pageWidth: CGFloat = 595

    static func write(pages: [URL], to destination: URL, title: String) throws {
        guard !pages.isEmpty else { throw PDFExporterError.noPages }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: title,
            kCGPDFContextCreator as String: "ScanApp"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: 842), format: format)
        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).pdf")
        try renderer.writePDF(to: temp) { ctx in
            for url in pages {
                autoreleasepool {
                    guard let image = UIImage(contentsOfFile: url.path), image.size.width > 0 else { return }
                    let height = pageWidth * image.size.height / image.size.width
                    let rect = CGRect(x: 0, y: 0, width: pageWidth, height: height)
                    ctx.beginPage(withBounds: rect, pageInfo: [:])
                    image.draw(in: rect)
                }
            }
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: destination)
        }
    }
}
