import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Vision

extension Quad {
    init(_ o: VNRectangleObservation) {
        self.init(topLeft: o.topLeft, topRight: o.topRight, bottomRight: o.bottomRight, bottomLeft: o.bottomLeft)
    }
}

/// Zoekt per camerabeeld de pagina (Vision) en meet scherpte, helderheid en vingerafdruk.
final class DocumentDetector {
    private let request = VNDetectDocumentSegmentationRequest()
    var minConfidence: Float = 0.8

    func analyze(_ pb: CVPixelBuffer, orientation: CGImagePropertyOrientation,
                 distance: Double?, time: TimeInterval) -> FrameAnalysis {
        var quad: Quad?
        let gray = GrayImage.from(pixelBuffer: pb, step: 4)
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: orientation, options: [:])
        if (try? handler.perform([request])) != nil,
           let obs = request.results?.first, obs.confidence >= minConfidence {
            let candidate = Quad(obs)
            // Op een egaal donker vlak "ziet" Vision soms een pagina. Alleen lichte vlakken zijn papier.
            if orientation != .up || gray.map({ Self.looksLikePaper(candidate, in: $0) }) ?? true {
                quad = candidate
            }
        }
        return FrameAnalysis(
            quad: quad,
            sharpness: gray?.laplacianVariance(inset: 0.2) ?? 0,
            brightness: gray?.mean ?? 0,
            signature: gray?.signature(grid: 8) ?? [],
            distance: distance,
            time: time
        )
    }

    /// Papier is licht, en lichter dan de ondergrond (tenzij het bijna het hele beeld vult).
    static func looksLikePaper(_ quad: Quad, in gray: GrayImage,
                               minBrightness: Double = 0.3, minContrast: Double = 0.08) -> Bool {
        let inside = gray.mean(inQuadBounds: quad, shrink: 0.2)
        guard inside >= minBrightness else { return false }
        let area = min(0.99, max(0, quad.area))
        if area > 0.6 { return true }
        let outside = (gray.mean - inside * area) / (1 - area)
        return inside - outside >= minContrast
    }

    /// Zoekt de pagina op een volledige (rechtopstaande) foto.
    static func detectQuad(in image: CIImage, minConfidence: Float = 0.5) -> Quad? {
        let request = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first, obs.confidence >= minConfidence else { return nil }
        return Quad(obs)
    }
}
