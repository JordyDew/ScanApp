import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

struct ProcessingOptions {
    var enhance = true
    var straighten = true
    var splitBooks = false
    var maxSide: CGFloat = 2400
    var jpegQuality: CGFloat = 0.75
}

struct ProcessedPage {
    /// JPEG-gegevens, één per pagina (twee bij een gesplitst boek).
    var jpegs: [Data]
    var issues: [PageIssue]
}

/// Maakt van een camerafoto een nette pagina: perspectief, bijsnijden, rechtzetten, contrast, eventueel splitsen.
final class PageProcessor {
    private let context = CIContext(options: [.cacheIntermediates: false])

    func process(photoData: Data, fallbackQuad: Quad?, options: ProcessingOptions) -> ProcessedPage? {
        guard var image = CIImage(data: photoData, options: [.applyOrientationProperty: true]) else { return nil }
        image = Self.toOrigin(image)
        var issues: [PageIssue] = []

        // 1. Pagina zoeken op de volledige foto, anders de vierhoek uit het voorbeeldbeeld gebruiken.
        if let quad = DocumentDetector.detectQuad(in: image) ?? fallbackQuad {
            if QualityCheck.isCutOff(quad) { issues.append(.cutOff) }
            image = perspectiveCorrect(image, quad: quad)
        } else {
            issues.append(.noEdges)
        }

        // 2. Verkleinen tot een redelijke grootte (A4 aan ongeveer 290 dpi).
        image = downscale(image, maxSide: options.maxSide)

        // 3. Rechtzetten.
        if options.straighten, let small = render(downscale(image, maxSide: 1200)) {
            let o = OrientationDetector.detect(small)
            if o != .up { image = Self.toOrigin(image.oriented(o)) }
        }

        // 4. Contrast verbeteren.
        if options.enhance { image = enhance(image) }

        // 5. Open boek splitsen.
        var parts = [image]
        if options.splitBooks, BookSplitter.isSpread(width: image.extent.width, height: image.extent.height),
           let small = render(downscale(image, maxSide: 800)), let gray = GrayImage.from(cgImage: small, maxSide: 800) {
            let fraction = BookSplitter.gutterFraction(columnMeans: gray.columnMeans())
            parts = BookSplitter.split(image, at: fraction)
        }

        // 6. Renderen, controleren en als JPEG verpakken.
        var jpegs: [Data] = []
        for part in parts {
            guard let cg = render(part) else { return nil }
            if let gray = GrayImage.from(cgImage: cg, maxSide: 800) {
                for issue in QualityCheck.evaluate(gray) where !issues.contains(issue) {
                    issues.append(issue)
                }
            }
            guard let data = UIImage(cgImage: cg).jpegData(compressionQuality: options.jpegQuality) else { return nil }
            jpegs.append(data)
        }
        return ProcessedPage(jpegs: jpegs, issues: issues)
    }

    private func perspectiveCorrect(_ image: CIImage, quad: Quad) -> CIImage {
        let w = image.extent.width, h = image.extent.height
        func p(_ pt: CGPoint) -> CGPoint { CGPoint(x: pt.x * w, y: pt.y * h) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = image
        f.topLeft = p(quad.topLeft)
        f.topRight = p(quad.topRight)
        f.bottomRight = p(quad.bottomRight)
        f.bottomLeft = p(quad.bottomLeft)
        guard let out = f.outputImage else { return image }
        return Self.toOrigin(out)
    }

    private func downscale(_ image: CIImage, maxSide: CGFloat) -> CIImage {
        let longest = max(image.extent.width, image.extent.height)
        guard longest > maxSide, longest > 0 else { return image }
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(maxSide / longest)
        f.aspectRatio = 1
        guard let out = f.outputImage else { return image }
        return Self.toOrigin(out)
    }

    private func enhance(_ image: CIImage) -> CIImage {
        if let f = CIFilter(name: "CIDocumentEnhancer") {
            f.setValue(image, forKey: kCIInputImageKey)
            if f.inputKeys.contains("inputAmount") { f.setValue(1.0, forKey: "inputAmount") }
            if let out = f.outputImage { return out.cropped(to: image.extent) }
        }
        let f = CIFilter.colorControls()
        f.inputImage = image
        f.contrast = 1.15
        f.brightness = 0.02
        return f.outputImage?.cropped(to: image.extent) ?? image
    }

    private func render(_ image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent.integral)
    }

    private static func toOrigin(_ image: CIImage) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }
}
