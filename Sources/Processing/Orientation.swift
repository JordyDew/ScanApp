import CoreGraphics
import ImageIO
import Vision

/// Bepaalt hoe een pagina gedraaid moet worden zodat de tekst rechtop staat.
/// Gebruikt Vision op het toestel; de gevonden tekst wordt meteen weggegooid en nergens bewaard.
enum OrientationDetector {
    static func detect(_ image: CGImage) -> CGImagePropertyOrientation {
        let upScore = score(image, .up)
        if upScore >= 8 { return .up }
        var best: (CGImagePropertyOrientation, Double) = (.up, upScore)
        for o in [CGImagePropertyOrientation.down, .right, .left] {
            let s = score(image, o)
            if s > best.1 { best = (o, s) }
        }
        if best.0 != .up && best.1 >= 2 && best.1 > upScore * 1.5 {
            return best.0
        }
        return .up
    }

    private static func score(_ image: CGImage, _ orientation: CGImagePropertyOrientation) -> Double {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
        guard (try? handler.perform([request])) != nil, let results = request.results else { return 0 }
        var total = 0.0
        for obs in results {
            guard let c = obs.topCandidates(1).first, c.string.count >= 3 else { continue }
            total += Double(c.confidence)
        }
        return total
    }
}
