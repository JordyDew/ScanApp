import CoreImage
import Foundation

/// Splitst een foto van een open boek in een linker- en rechterpagina.
enum BookSplitter {
    /// Een liggend beeld beschouwen we als twee pagina's naast elkaar.
    static func isSpread(width: Double, height: Double) -> Bool {
        height > 0 && width / height > 1.2
    }

    /// Zoekt de rugvouw: de donkerste kolom (na afvlakken) in het midden van het beeld.
    /// Geeft een fractie van de breedte terug (0...1).
    static func gutterFraction(columnMeans: [Double]) -> Double {
        let n = columnMeans.count
        guard n >= 10 else { return 0.5 }
        let window = max(1, n / 100)
        let start = Int(Double(n) * 0.35), end = Int(Double(n) * 0.65)
        var best = n / 2
        var bestValue = Double.greatestFiniteMagnitude
        for i in start..<end {
            let lo = max(0, i - window), hi = min(n - 1, i + window)
            var sum = 0.0
            for j in lo...hi { sum += columnMeans[j] }
            let v = sum / Double(hi - lo + 1)
            if v < bestValue { bestValue = v; best = i }
        }
        return Double(best) / Double(n)
    }

    /// Knipt het beeld bij `fraction` van de breedte. Eerst links, dan rechts.
    static func split(_ image: CIImage, at fraction: Double) -> [CIImage] {
        let e = image.extent
        let cut = (e.minX + e.width * fraction).rounded()
        let left = image.cropped(to: CGRect(x: e.minX, y: e.minY, width: cut - e.minX, height: e.height))
        let right = image.cropped(to: CGRect(x: cut, y: e.minY, width: e.maxX - cut, height: e.height))
        return [left, right].map { $0.transformed(by: CGAffineTransform(translationX: -$0.extent.minX, y: -$0.extent.minY)) }
    }
}
