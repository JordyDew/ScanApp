import CoreImage
import XCTest
@testable import ScanApp

final class ProcessingTests: XCTestCase {
    func testUniformImageIsBlank() {
        let img = GrayImage(width: 100, height: 100, pixels: Array(repeating: 240, count: 10_000))
        XCTAssertEqual(QualityCheck.evaluate(img), [.blank])
    }

    func testSharpTextLikeImageHasNoIssues() {
        var px = [UInt8](repeating: 245, count: 200 * 200)
        // Zwarte "tekstlijnen" met scherpe randen.
        for y in stride(from: 10, to: 190, by: 12) {
            for x in 10..<190 where (x / 7) % 3 != 0 {
                px[y * 200 + x] = 20
                px[(y + 1) * 200 + x] = 20
            }
        }
        let img = GrayImage(width: 200, height: 200, pixels: px)
        XCTAssertEqual(QualityCheck.evaluate(img), [])
    }

    func testSmoothGradientIsBlurry() {
        var px = [UInt8](repeating: 0, count: 200 * 200)
        for y in 0..<200 { for x in 0..<200 { px[y * 200 + x] = UInt8(x) } }
        let img = GrayImage(width: 200, height: 200, pixels: px)
        XCTAssertEqual(QualityCheck.evaluate(img), [.blurry])
    }

    func testCutOff() {
        XCTAssertTrue(QualityCheck.isCutOff(Quad.full))
        let inside = Quad(topLeft: CGPoint(x: 0.1, y: 0.9), topRight: CGPoint(x: 0.9, y: 0.9),
                          bottomRight: CGPoint(x: 0.9, y: 0.1), bottomLeft: CGPoint(x: 0.1, y: 0.1))
        XCTAssertFalse(QualityCheck.isCutOff(inside))
    }

    func testSignatureAndMean() {
        let img = GrayImage(width: 64, height: 64, pixels: Array(repeating: 255, count: 64 * 64))
        XCTAssertEqual(img.mean, 1, accuracy: 0.001)
        XCTAssertEqual(img.signature(grid: 8).count, 64)
        XCTAssertEqual(GuidanceEngine.difference(img.signature(), img.signature()), 0)
    }

    func testGutterIsFoundAtDarkColumn() {
        var means = [Double](repeating: 0.9, count: 400)
        for i in 205..<215 { means[i] = 0.3 }
        XCTAssertEqual(BookSplitter.gutterFraction(columnMeans: means), 0.525, accuracy: 0.02)
    }

    func testSpreadDetection() {
        XCTAssertTrue(BookSplitter.isSpread(width: 3000, height: 2000))
        XCTAssertFalse(BookSplitter.isSpread(width: 2000, height: 2800))
    }

    func testSplitProducesTwoHalves() {
        let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1000, height: 600))
        let parts = BookSplitter.split(image, at: 0.5)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].extent, CGRect(x: 0, y: 0, width: 500, height: 600))
        XCTAssertEqual(parts[1].extent, CGRect(x: 0, y: 0, width: 500, height: 600))
    }
}
