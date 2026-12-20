import CoreGraphics

/// De vier hoeken van een pagina, genormaliseerd (0...1).
/// Zelfde conventie als Vision en Core Image: oorsprong linksonder, y loopt naar boven.
/// "Boven" is dus de kant van de bovenrand van de iPhone (weg van jou als je de iPhone plat boven het papier houdt).
struct Quad: Equatable, Codable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    var points: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    var minX: Double { Double(points.map(\.x).min() ?? 0) }
    var maxX: Double { Double(points.map(\.x).max() ?? 0) }
    var minY: Double { Double(points.map(\.y).min() ?? 0) }
    var maxY: Double { Double(points.map(\.y).max() ?? 0) }

    var center: CGPoint {
        let p = points
        return CGPoint(x: p.map(\.x).reduce(0, +) / 4, y: p.map(\.y).reduce(0, +) / 4)
    }

    /// Oppervlakte als fractie van het hele beeld (shoelace-formule).
    var area: Double {
        let p = points
        var sum: CGFloat = 0
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4]
            sum += a.x * b.y - b.x * a.y
        }
        return Double(abs(sum) / 2)
    }

    /// Grootste verschuiving van een hoek ten opzichte van een andere vierhoek.
    func maxCornerShift(to other: Quad) -> Double {
        zip(points, other.points).map { Double(hypot($0.x - $1.x, $0.y - $1.y)) }.max() ?? 0
    }

    /// Raakt een rand van de vierhoek de rand van het beeld?
    func touchesEdge(margin: Double) -> Bool {
        minX < margin || minY < margin || maxX > 1 - margin || maxY > 1 - margin
    }

    static let full = Quad(topLeft: CGPoint(x: 0, y: 1), topRight: CGPoint(x: 1, y: 1),
                           bottomRight: CGPoint(x: 1, y: 0), bottomLeft: CGPoint(x: 0, y: 0))
}
