import Foundation

/// Wat de camera in één beeld zag. Wordt gevuld door DocumentDetector.
struct FrameAnalysis {
    var quad: Quad?
    /// Scherpte (Laplacian-variantie op een verkleind grijsbeeld).
    var sharpness: Double
    /// Gemiddelde helderheid 0...1.
    var brightness: Double
    /// Kleine "vingerafdruk" van het beeld, om te merken dat het papier gewisseld is.
    var signature: [Float]
    /// Afstand tot het papier in meter (LiDAR), als die beschikbaar is.
    var distance: Double?
    /// Tijdstip in seconden (ProcessInfo.systemUptime).
    var time: TimeInterval
}

enum Hint: Equatable {
    case tooDark, noPaper, higher, lower, left, right, forward, backward, holdStill, ready, turnPage, paused

    /// Wat VoiceOver uitspreekt. nil = niets zeggen.
    var spoken: String? {
        switch self {
        case .tooDark: return "Te donker"
        case .noPaper: return "Geen papier"
        case .higher: return "Hoger"
        case .lower: return "Lager"
        case .left: return "Naar links"
        case .right: return "Naar rechts"
        case .forward: return "Naar voren"
        case .backward: return "Naar achteren"
        case .holdStill: return "Stil houden"
        case .turnPage: return "Volgende pagina"
        case .ready, .paused: return nil
        }
    }
}

struct GuidanceOutput: Equatable {
    var hint: Hint
    /// 0 = geen papier, 1 = perfect. Bepaalt de toonhoogte.
    var score: Double
    var shouldCapture: Bool
}

struct GuidanceConfig {
    var edgeMargin = 0.02
    var minArea = 0.15
    var maxArea = 0.92
    var centerTolerance = 0.12
    var maxCornerShift = 0.015
    var stableDuration = 0.6
    var nextPageStableDuration = 0.9
    var minSharpness = 8.0
    var minBrightness = 0.12
    var changeThreshold: Float = 0.10
    /// Zoveel opeenvolgende beelden (0,1 s per beeld) moeten anders zijn voor we "papier gewisseld" besluiten.
    var changeFrames = 3
    var retryCooldown = 1.5
    /// Na het starten van de camera even geen foto's: belichting en focus moeten eerst tot rust komen.
    var startDelay = 1.5
    var minLiDARDistance = 0.12
}

/// Zet wat de camera ziet om in een aanwijzing en beslist wanneer er een foto genomen wordt.
/// Bevat geen camera- of UI-code, zodat het met tests te controleren is.
final class GuidanceEngine {
    enum Phase: Equatable { case seeking, waitingForChange }

    var config = GuidanceConfig()
    /// true: na een foto vanzelf wachten op de volgende pagina. false: wachten op de knop "Volgende pagina".
    var autoAdvance = true

    private(set) var phase: Phase = .seeking
    private(set) var armed = true
    private var stableSince: TimeInterval?
    private var previousQuad: Quad?
    private var capturedSignature: [Float]?
    private var requiredStable: Double
    private var cooldownUntil: TimeInterval = 0
    private var changedFrames = 0

    init(config: GuidanceConfig = GuidanceConfig()) {
        self.config = config
        self.requiredStable = config.stableDuration
    }

    func process(_ f: FrameAnalysis) -> GuidanceOutput {
        if !armed {
            return GuidanceOutput(hint: .paused, score: score(for: f.quad), shouldCapture: false)
        }

        if phase == .waitingForChange {
            // Pas gewisseld als het beeld enkele beelden na elkaar duidelijk anders is dan bij de vorige foto.
            // Een pagina die even niet herkend wordt, telt dus niet als wissel.
            let differs: Bool
            if let sig = capturedSignature, !sig.isEmpty, !f.signature.isEmpty {
                differs = Self.difference(sig, f.signature) > config.changeThreshold
            } else {
                differs = f.quad == nil
            }
            changedFrames = differs ? changedFrames + 1 : 0
            guard changedFrames >= config.changeFrames else {
                return GuidanceOutput(hint: .turnPage, score: 0, shouldCapture: false)
            }
            changedFrames = 0
            phase = .seeking
            stableSince = nil
            previousQuad = nil
            requiredStable = config.nextPageStableDuration
        }

        if f.brightness < config.minBrightness {
            stableSince = nil
            return GuidanceOutput(hint: .tooDark, score: 0, shouldCapture: false)
        }

        guard let quad = f.quad else {
            stableSince = nil
            previousQuad = nil
            if let d = f.distance, d > 0, d < config.minLiDARDistance {
                return GuidanceOutput(hint: .higher, score: 0, shouldCapture: false)
            }
            return GuidanceOutput(hint: .noPaper, score: 0, shouldCapture: false)
        }

        let s = score(for: quad)
        if let hint = positionHint(for: quad) {
            stableSince = nil
            previousQuad = quad
            return GuidanceOutput(hint: hint, score: s, shouldCapture: false)
        }

        let moved = previousQuad.map { quad.maxCornerShift(to: $0) > config.maxCornerShift } ?? false
        previousQuad = quad
        if moved || f.sharpness < config.minSharpness {
            stableSince = nil
            return GuidanceOutput(hint: .holdStill, score: max(s, 0.8), shouldCapture: false)
        }

        let since = stableSince ?? f.time
        stableSince = since
        if f.time >= cooldownUntil, f.time - since >= requiredStable {
            return GuidanceOutput(hint: .ready, score: 1, shouldCapture: true)
        }
        return GuidanceOutput(hint: .ready, score: max(s, 0.9), shouldCapture: false)
    }

    /// Na een foto (automatisch of met de knop).
    /// Geen automatische foto voor `now + startDelay` (bij het starten van de camera).
    func holdOff(now: TimeInterval) {
        cooldownUntil = max(cooldownUntil, now + config.startDelay)
    }

    func didCapture(signature: [Float]) {
        changedFrames = 0
        capturedSignature = signature
        stableSince = nil
        previousQuad = nil
        if autoAdvance {
            phase = .waitingForChange
            armed = true
        } else {
            phase = .seeking
            armed = false
        }
    }

    /// Knop "Volgende pagina" in de modus met knop.
    func arm() {
        changedFrames = 0
        armed = true
        phase = .seeking
        stableSince = nil
        previousQuad = nil
        requiredStable = config.stableDuration
    }

    /// De pagina werd afgekeurd (onscherp, afgesneden, leeg): dezelfde pagina opnieuw proberen.
    func retry(now: TimeInterval) {
        changedFrames = 0
        armed = true
        phase = .seeking
        stableSince = nil
        previousQuad = nil
        requiredStable = config.stableDuration
        cooldownUntil = now + config.retryCooldown
    }

    func positionHint(for quad: Quad) -> Hint? {
        let m = config.edgeMargin
        let cutLeft = quad.minX < m
        let cutRight = quad.maxX > 1 - m
        let cutBottom = quad.minY < m
        let cutTop = quad.maxY > 1 - m
        if (cutLeft && cutRight) || (cutTop && cutBottom) { return .higher }
        let area = quad.area
        if area > config.maxArea { return .higher }
        if cutLeft { return .left }
        if cutRight { return .right }
        if cutTop { return .forward }
        if cutBottom { return .backward }
        if area < config.minArea { return .lower }
        let c = quad.center
        let dx = Double(c.x) - 0.5
        let dy = Double(c.y) - 0.5
        if max(abs(dx), abs(dy)) > config.centerTolerance {
            if abs(dx) >= abs(dy) { return dx < 0 ? .left : .right }
            return dy > 0 ? .forward : .backward
        }
        return nil
    }

    func score(for quad: Quad?) -> Double {
        guard let q = quad else { return 0 }
        let coverage = min(1, max(0, (q.area - 0.05) / 0.45))
        let c = q.center
        let off = hypot(Double(c.x) - 0.5, Double(c.y) - 0.5)
        let centered = max(0, 1 - off / 0.5)
        var s = 0.5 * coverage + 0.5 * centered
        if q.touchesEdge(margin: config.edgeMargin) { s = min(s, 0.4) }
        return s
    }

    static func difference(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        var sum: Float = 0
        for i in 0..<a.count { sum += abs(a[i] - b[i]) }
        return sum / Float(a.count)
    }
}
