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
    var minConfidence: Float = 0.6

    func analyze(_ pb: CVPixelBuffer, orientation: CGImagePropertyOrientation,
                 distance: Double?, time: TimeInterval) -> FrameAnalysis {
        var quad: Quad?
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: orientation, options: [:])
        if (try? handler.perform([request])) != nil,
           let obs = request.results?.first, obs.confidence >= minConfidence {
            quad = Quad(obs)
        }
        let gray = GrayImage.from(pixelBuffer: pb, step: 4)
        return FrameAnalysis(
            quad: quad,
            sharpness: gray?.laplacianVariance(inset: 0.2) ?? 0,
            brightness: gray?.mean ?? 0,
            signature: gray?.signature(grid: 8) ?? [],
            distance: distance,
            time: time
        )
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
