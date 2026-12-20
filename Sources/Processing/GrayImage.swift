import CoreGraphics
import CoreVideo
import Foundation

/// Eenvoudig 8-bit grijsbeeld voor snelle metingen (scherpte, helderheid, leegte, rugvouw).
struct GrayImage {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    subscript(x: Int, y: Int) -> UInt8 { pixels[y * width + x] }

    /// Neemt elke `step`-de pixel uit het Y-vlak (helderheid) van een camerabeeld.
    static func from(pixelBuffer pb: CVPixelBuffer, step: Int = 4) -> GrayImage? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let planar = CVPixelBufferIsPlanar(pb)
        guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(pb, 0) : CVPixelBufferGetBaseAddress(pb) else { return nil }
        let w = planar ? CVPixelBufferGetWidthOfPlane(pb, 0) : CVPixelBufferGetWidth(pb)
        let h = planar ? CVPixelBufferGetHeightOfPlane(pb, 0) : CVPixelBufferGetHeight(pb)
        let rowBytes = planar ? CVPixelBufferGetBytesPerRowOfPlane(pb, 0) : CVPixelBufferGetBytesPerRow(pb)
        let ow = w / step, oh = h / step
        guard ow > 2, oh > 2 else { return nil }
        let src = base.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: ow * oh)
        for y in 0..<oh {
            let row = src + (y * step) * rowBytes
            for x in 0..<ow {
                out[y * ow + x] = row[x * step]
            }
        }
        return GrayImage(width: ow, height: oh, pixels: out)
    }

    /// Tekent een CGImage verkleind in grijs (langste zijde = maxSide).
    static func from(cgImage: CGImage, maxSide: Int = 800) -> GrayImage? {
        let scale = min(1, Double(maxSide) / Double(max(cgImage.width, cgImage.height)))
        let w = max(3, Int(Double(cgImage.width) * scale))
        let h = max(3, Int(Double(cgImage.height) * scale))
        var out = [UInt8](repeating: 0, count: w * h)
        let ok = out.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? GrayImage(width: w, height: h, pixels: out) : nil
    }

    /// Gemiddelde helderheid 0...1.
    var mean: Double {
        guard !pixels.isEmpty else { return 0 }
        var sum = 0
        for p in pixels { sum += Int(p) }
        return Double(sum) / Double(pixels.count) / 255
    }

    /// Gemiddelde helderheid (0...1) binnen de omhullende rechthoek van een vierhoek,
    /// aan elke kant `shrink` (fractie) kleiner gemaakt. De vierhoek gebruikt y naar boven.
    func mean(inQuadBounds quad: Quad, shrink: Double = 0) -> Double {
        let w = quad.maxX - quad.minX, h = quad.maxY - quad.minY
        let x0 = quad.minX + w * shrink, x1 = quad.maxX - w * shrink
        let y0 = quad.minY + h * shrink, y1 = quad.maxY - h * shrink
        // Beeldrijen lopen van boven naar onder: y omkeren.
        let px0 = max(0, min(width - 1, Int(x0 * Double(width))))
        let px1 = max(px0 + 1, min(width, Int(x1 * Double(width))))
        let py0 = max(0, min(height - 1, Int((1 - y1) * Double(height))))
        let py1 = max(py0 + 1, min(height, Int((1 - y0) * Double(height))))
        var sum = 0, n = 0
        for y in py0..<py1 {
            let r = y * width
            for x in px0..<px1 { sum += Int(pixels[r + x]); n += 1 }
        }
        return n > 0 ? Double(sum) / Double(n) / 255 : 0
    }

    /// Standaardafwijking in grijswaarden (0...255).
    var standardDeviation: Double {
        guard !pixels.isEmpty else { return 0 }
        let m = mean * 255
        var sum = 0.0
        for p in pixels { let d = Double(p) - m; sum += d * d }
        return (sum / Double(pixels.count)).squareRoot()
    }

    /// Variantie van de Laplaciaan: hoog = scherp, laag = wazig of leeg.
    /// `inset` laat een rand weg (fractie van breedte/hoogte).
    func laplacianVariance(inset: Double = 0) -> Double {
        let x0 = max(1, Int(Double(width) * inset)), x1 = min(width - 1, width - Int(Double(width) * inset))
        let y0 = max(1, Int(Double(height) * inset)), y1 = min(height - 1, height - Int(Double(height) * inset))
        guard x1 > x0, y1 > y0 else { return 0 }
        var sum = 0.0, sumSq = 0.0
        var n = 0.0
        for y in y0..<y1 {
            let r = y * width
            for x in x0..<x1 {
                let c = Int(pixels[r + x]) * 4
                let l = c - Int(pixels[r + x - 1]) - Int(pixels[r + x + 1])
                    - Int(pixels[r - width + x]) - Int(pixels[r + width + x])
                let v = Double(l)
                sum += v
                sumSq += v * v
                n += 1
            }
        }
        let m = sum / n
        return sumSq / n - m * m
    }

    /// Rooster van gemiddelde helderheden (grid x grid), waarden 0...1.
    func signature(grid: Int = 8) -> [Float] {
        var out = [Float](repeating: 0, count: grid * grid)
        for gy in 0..<grid {
            for gx in 0..<grid {
                let xs = gx * width / grid, xe = (gx + 1) * width / grid
                let ys = gy * height / grid, ye = (gy + 1) * height / grid
                var sum = 0, n = 0
                var y = ys
                while y < ye {
                    var x = xs
                    while x < xe { sum += Int(pixels[y * width + x]); n += 1; x += 2 }
                    y += 2
                }
                out[gy * grid + gx] = n > 0 ? Float(sum) / Float(n) / 255 : 0
            }
        }
        return out
    }

    /// Gemiddelde helderheid per kolom (0...1).
    func columnMeans() -> [Double] {
        var out = [Double](repeating: 0, count: width)
        for x in 0..<width {
            var sum = 0
            for y in 0..<height { sum += Int(pixels[y * width + x]) }
            out[x] = Double(sum) / Double(height) / 255
        }
        return out
    }
}
