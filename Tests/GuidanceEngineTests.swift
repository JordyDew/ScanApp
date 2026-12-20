import CoreGraphics
import XCTest
@testable import ScanApp

final class GuidanceEngineTests: XCTestCase {
    private func quad(minX: CGFloat, minY: CGFloat, maxX: CGFloat, maxY: CGFloat) -> Quad {
        Quad(topLeft: CGPoint(x: minX, y: maxY), topRight: CGPoint(x: maxX, y: maxY),
             bottomRight: CGPoint(x: maxX, y: minY), bottomLeft: CGPoint(x: minX, y: minY))
    }

    private var goodQuad: Quad { quad(minX: 0.15, minY: 0.1, maxX: 0.85, maxY: 0.9) }

    private func frame(_ q: Quad?, time: TimeInterval, signature: [Float] = Array(repeating: 0.5, count: 64),
                       sharpness: Double = 100, brightness: Double = 0.6, distance: Double? = nil) -> FrameAnalysis {
        FrameAnalysis(quad: q, sharpness: sharpness, brightness: brightness, signature: signature,
                      distance: distance, time: time)
    }

    func testNoPaper() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(nil, time: 0)).hint, .noPaper)
    }

    func testTooCloseWithLiDARSaysHigher() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(nil, time: 0, distance: 0.08)).hint, .higher)
    }

    func testTooDark() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(goodQuad, time: 0, brightness: 0.05)).hint, .tooDark)
    }

    func testSmallPaperSaysLower() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(quad(minX: 0.4, minY: 0.4, maxX: 0.6, maxY: 0.6), time: 0)).hint, .lower)
    }

    func testCutEdgesGiveDirections() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(quad(minX: 0.0, minY: 0.2, maxX: 0.6, maxY: 0.8), time: 0)).hint, .left)
        XCTAssertEqual(e.process(frame(quad(minX: 0.4, minY: 0.2, maxX: 1.0, maxY: 0.8), time: 0)).hint, .right)
        XCTAssertEqual(e.process(frame(quad(minX: 0.2, minY: 0.4, maxX: 0.8, maxY: 1.0), time: 0)).hint, .forward)
        XCTAssertEqual(e.process(frame(quad(minX: 0.2, minY: 0.0, maxX: 0.8, maxY: 0.6), time: 0)).hint, .backward)
        XCTAssertEqual(e.process(frame(quad(minX: 0.0, minY: 0.2, maxX: 1.0, maxY: 0.8), time: 0)).hint, .higher)
    }

    func testOffCenterGivesDirection() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(quad(minX: 0.05, minY: 0.2, maxX: 0.6, maxY: 0.8), time: 0)).hint, .left)
    }

    func testCapturesAfterStablePeriod() {
        let e = GuidanceEngine()
        XCTAssertFalse(e.process(frame(goodQuad, time: 0)).shouldCapture)
        XCTAssertFalse(e.process(frame(goodQuad, time: 0.3)).shouldCapture)
        XCTAssertTrue(e.process(frame(goodQuad, time: 0.7)).shouldCapture)
    }

    func testMovementResetsStability() {
        let e = GuidanceEngine()
        _ = e.process(frame(goodQuad, time: 0))
        let moved = quad(minX: 0.18, minY: 0.12, maxX: 0.88, maxY: 0.92)
        XCTAssertEqual(e.process(frame(moved, time: 0.5)).hint, .holdStill)
        XCTAssertFalse(e.process(frame(moved, time: 0.8)).shouldCapture)
        XCTAssertTrue(e.process(frame(moved, time: 1.5)).shouldCapture)
    }

    func testBlurryFrameSaysHoldStill() {
        let e = GuidanceEngine()
        XCTAssertEqual(e.process(frame(goodQuad, time: 0, sharpness: 1)).hint, .holdStill)
    }

    func testWaitsForPageChangeAfterCapture() {
        let e = GuidanceEngine()
        let sig = Array(repeating: Float(0.5), count: 64)
        e.didCapture(signature: sig)
        // Zelfde beeld: niet opnieuw fotograferen.
        for t in stride(from: 0.0, through: 3.0, by: 0.1) {
            let out = e.process(frame(goodQuad, time: t, signature: sig))
            XCTAssertFalse(out.shouldCapture)
            XCTAssertEqual(out.hint, .turnPage)
        }
        // Ander beeld gedurende drie beelden: daarna, na een stille periode, wel.
        let other = Array(repeating: Float(0.8), count: 64)
        XCTAssertEqual(e.process(frame(goodQuad, time: 4.0, signature: other)).hint, .turnPage)
        XCTAssertEqual(e.process(frame(goodQuad, time: 4.1, signature: other)).hint, .turnPage)
        XCTAssertFalse(e.process(frame(goodQuad, time: 4.2, signature: other)).shouldCapture)
        XCTAssertEqual(e.phase, .seeking)
        XCTAssertFalse(e.process(frame(goodQuad, time: 4.8, signature: other)).shouldCapture)
        XCTAssertTrue(e.process(frame(goodQuad, time: 5.2, signature: other)).shouldCapture)
    }

    /// Als de herkenning even wegvalt maar het beeld hetzelfde blijft, mag er geen nieuwe foto komen.
    func testFlickeringDetectionDoesNotCountAsChange() {
        let e = GuidanceEngine()
        let sig = Array(repeating: Float(0.5), count: 64)
        e.didCapture(signature: sig)
        for i in 0..<50 {
            let t = Double(i) * 0.1
            let q: Quad? = i % 2 == 0 ? nil : goodQuad
            XCTAssertFalse(e.process(frame(q, time: t, signature: sig)).shouldCapture)
        }
        XCTAssertEqual(e.phase, .waitingForChange)
    }

    /// Eén afwijkend beeld (bijvoorbeeld een lichtflits) is nog geen wissel.
    func testSingleDifferentFrameIsNotAChange() {
        let e = GuidanceEngine()
        let sig = Array(repeating: Float(0.5), count: 64)
        let other = Array(repeating: Float(0.9), count: 64)
        e.didCapture(signature: sig)
        _ = e.process(frame(goodQuad, time: 0, signature: other))
        _ = e.process(frame(goodQuad, time: 0.1, signature: sig))
        _ = e.process(frame(goodQuad, time: 0.2, signature: other))
        XCTAssertEqual(e.phase, .waitingForChange)
    }

    func testPaperRemovedCountsAsChange() {
        let e = GuidanceEngine()
        let sig = Array(repeating: Float(0.7), count: 64)
        let dark = Array(repeating: Float(0.1), count: 64)
        e.didCapture(signature: sig)
        for i in 0..<3 {
            _ = e.process(frame(nil, time: Double(i) * 0.1, signature: dark))
        }
        XCTAssertEqual(e.phase, .seeking)
    }

    func testNoCaptureRightAfterStart() {
        let e = GuidanceEngine()
        e.holdOff(now: 0)
        _ = e.process(frame(goodQuad, time: 0))
        XCTAssertFalse(e.process(frame(goodQuad, time: 0.8)).shouldCapture)
        XCTAssertFalse(e.process(frame(goodQuad, time: 1.4)).shouldCapture)
        XCTAssertTrue(e.process(frame(goodQuad, time: 1.6)).shouldCapture)
    }

    func testManualModeWaitsForButton() {
        let e = GuidanceEngine()
        e.autoAdvance = false
        e.didCapture(signature: [])
        XCTAssertFalse(e.armed)
        XCTAssertEqual(e.process(frame(goodQuad, time: 0)).hint, .paused)
        XCTAssertFalse(e.process(frame(goodQuad, time: 5)).shouldCapture)
        e.arm()
        _ = e.process(frame(goodQuad, time: 10))
        XCTAssertTrue(e.process(frame(goodQuad, time: 10.7)).shouldCapture)
    }

    func testRetryHasCooldown() {
        let e = GuidanceEngine()
        e.retry(now: 0)
        _ = e.process(frame(goodQuad, time: 0))
        XCTAssertFalse(e.process(frame(goodQuad, time: 1.0)).shouldCapture)
        XCTAssertTrue(e.process(frame(goodQuad, time: 1.6)).shouldCapture)
    }

    func testScoreIsHigherWhenBetterPlaced() {
        let e = GuidanceEngine()
        let small = e.score(for: quad(minX: 0.0, minY: 0.0, maxX: 0.2, maxY: 0.2))
        let good = e.score(for: goodQuad)
        XCTAssertGreaterThan(good, small)
        XCTAssertEqual(e.score(for: nil), 0)
    }

    func testQuadArea() {
        XCTAssertEqual(quad(minX: 0, minY: 0, maxX: 0.5, maxY: 0.5).area, 0.25, accuracy: 0.0001)
        XCTAssertEqual(Quad.full.area, 1, accuracy: 0.0001)
    }
}
