import Foundation

enum PageIssue: Equatable {
    case blank, blurry, cutOff, noEdges

    var spoken: String {
        switch self {
        case .blank: return "Pagina lijkt leeg."
        case .blurry: return "Pagina is onscherp."
        case .cutOff: return "Pagina is afgesneden."
        case .noEdges: return "Geen paginaranden gevonden."
        }
    }
}

/// Controleert een bewerkte pagina. De drempels zijn een vertrekpunt en worden afgesteld na echte tests.
enum QualityCheck {
    /// Onder deze standaardafwijking (grijswaarden) is de pagina zo goed als egaal: leeg.
    static var blankStandardDeviation = 7.0
    /// Onder deze Laplacian-variantie (op 800 pixels breed) is de pagina onscherp.
    static var blurThreshold = 40.0
    /// Hoe dicht bij de rand van de foto een hoek mag liggen voor we "afgesneden" zeggen.
    static var edgeMargin = 0.008

    /// Onder deze gemiddelde helderheid is het geen papier maar een donker vlak.
    static var minPageBrightness = 0.2

    static func evaluate(_ gray: GrayImage) -> [PageIssue] {
        if gray.mean < minPageBrightness { return [.blank] }
        if gray.standardDeviation < blankStandardDeviation { return [.blank] }
        if gray.laplacianVariance(inset: 0.05) < blurThreshold { return [.blurry] }
        return []
    }

    static func isCutOff(_ quad: Quad) -> Bool {
        quad.touchesEdge(margin: edgeMargin)
    }
}
