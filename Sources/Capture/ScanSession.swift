import Foundation
import SwiftUI

/// Stuurt één scansessie aan: camera, begeleiding, foto's, verwerking en opslag.
@MainActor
final class ScanSession: NSObject, ObservableObject {
    enum State: Equatable { case starting, scanning, noPermission, failed }

    @Published private(set) var state: State = .starting
    @Published private(set) var pageCount: Int
    @Published private(set) var status = "Camera starten"
    @Published private(set) var hasRejectedPage = false
    @Published private(set) var waitingForNextButton = false
    @Published private(set) var processingCount = 0

    let documentID: UUID
    let camera = CameraController()

    private let store: ScanStore
    private let engine = GuidanceEngine()
    private let announcer = Announcer()
    private let tones = TonePlayer()
    private let processor = PageProcessor()
    private let processingQueue = DispatchQueue(label: "scanapp.processing", qos: .userInitiated)

    private var lastFrame: FrameAnalysis?
    private var lastScore = 0.0
    private var lastHint: Hint = .noPaper
    private var captureInFlight = false
    private var rejectedJPEGs: [Data] = []
    private var toneTimer: Timer?
    private var darkSince: TimeInterval?
    private var options = ProcessingOptions()
    private var autoTorch = true
    private var stopped = false

    init(documentID: UUID, store: ScanStore) {
        self.documentID = documentID
        self.store = store
        self.pageCount = store.document(documentID)?.pages.count ?? 0
        super.init()
    }

    // MARK: Starten en stoppen

    func start() async {
        let d = UserDefaults.standard
        engine.autoAdvance = d.bool(forKey: SettingsKey.autoAdvance)
        tones.isEnabled = d.bool(forKey: SettingsKey.tones)
        options.enhance = d.bool(forKey: SettingsKey.enhance)
        options.straighten = d.bool(forKey: SettingsKey.straighten)
        options.splitBooks = d.bool(forKey: SettingsKey.splitBooks)
        autoTorch = d.bool(forKey: SettingsKey.autoTorch)

        guard await CameraController.requestAccess() else {
            state = .noPermission
            status = "Geen toegang tot de camera"
            announcer.important("Geen toegang tot de camera. Zet de toegang aan in Instellingen, ScanApp, Camera.")
            return
        }
        do {
            try await camera.configure(useLiDAR: d.bool(forKey: SettingsKey.useLiDAR))
        } catch {
            state = .failed
            status = "Camera kon niet starten"
            announcer.important("De camera kon niet starten.")
            return
        }
        guard !stopped else { return }
        camera.delegate = self
        engine.holdOff(now: ProcessInfo.processInfo.systemUptime)
        camera.start()
        tones.start()
        state = .scanning
        status = pageCount == 0 ? "Klaar om te scannen" : "\(pageCount) pagina's, klaar voor de volgende"
        announcer.important(pageCount == 0
            ? "Camera klaar. Houd de iPhone boven het papier."
            : "Camera klaar. \(pageCount) pagina's. Leg de volgende pagina.")
        toneTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        stopped = true
        toneTimer?.invalidate()
        toneTimer = nil
        camera.delegate = nil
        camera.stop()
        tones.stop()
    }

    // MARK: Knoppen

    func manualCapture() {
        guard state == .scanning else { return }
        capture(fallbackQuad: lastFrame?.quad)
    }

    func nextPage() {
        engine.arm()
        waitingForNextButton = false
        status = "Zoekt de volgende pagina"
        announcer.important("Zoekt de volgende pagina")
    }

    func keepRejected() {
        guard !rejectedJPEGs.isEmpty else { return }
        let jpegs = rejectedJPEGs
        rejectedJPEGs = []
        hasRejectedPage = false
        save(jpegs)
        engine.didCapture(signature: lastFrame?.signature ?? [])
        waitingForNextButton = !engine.autoAdvance
    }

    /// Stopt de scan en maakt de pdf. Geeft het aantal pagina's terug.
    func finish() -> Int {
        stop()
        return pageCount
    }

    // MARK: Beelden van de camera

    private func handle(_ frame: FrameAnalysis) {
        guard state == .scanning, !captureInFlight else { return }
        lastFrame = frame

        // Lamp automatisch aan als het lang te donker is.
        if autoTorch, !camera.isTorchOn {
            if frame.brightness < engine.config.minBrightness + 0.05 {
                if darkSince == nil { darkSince = frame.time }
                if let since = darkSince, frame.time - since > 1.5 {
                    camera.setTorch(true)
                    announcer.important("Lamp aan")
                }
            } else {
                darkSince = nil
            }
        }

        let out = engine.process(frame)
        lastScore = out.score
        if out.hint != lastHint || out.hint == .noPaper || out.hint == .holdStill {
            if let text = out.hint.spoken { announcer.hint(text) }
        }
        lastHint = out.hint
        if out.hint != .paused { status = out.hint.spoken ?? "Goed zo" }
        if out.shouldCapture { capture(fallbackQuad: frame.quad) }
    }

    private func tick() {
        guard state == .scanning, !captureInFlight else { return }
        switch lastHint {
        case .paused, .turnPage: return
        default: tones.guide(score: lastScore)
        }
    }

    // MARK: Foto en verwerking

    private func capture(fallbackQuad: Quad?) {
        guard !captureInFlight else { return }
        captureInFlight = true
        status = "Foto"
        tones.shutter()
        pendingFallbackQuad = fallbackQuad
        camera.capturePhoto()
    }

    private var pendingFallbackQuad: Quad?

    private func didCapture(_ data: Data?) {
        captureInFlight = false
        guard let data else {
            announcer.important("Foto mislukt, probeer opnieuw.")
            engine.retry(now: ProcessInfo.processInfo.systemUptime)
            return
        }
        engine.didCapture(signature: lastFrame?.signature ?? [])
        if !engine.autoAdvance { waitingForNextButton = true }
        processingCount += 1
        let quad = pendingFallbackQuad
        let options = self.options
        let processor = self.processor
        processingQueue.async { [weak self] in
            let result = processor.process(photoData: data, fallbackQuad: quad, options: options)
            Task { @MainActor in
                self?.didProcess(result)
            }
        }
    }

    private func didProcess(_ result: ProcessedPage?) {
        processingCount -= 1
        guard let result, !result.jpegs.isEmpty else {
            tones.warning()
            announcer.important("Verwerken mislukt. Scan de pagina opnieuw.")
            engine.retry(now: ProcessInfo.processInfo.systemUptime)
            waitingForNextButton = false
            return
        }
        if !result.issues.isEmpty {
            rejectedJPEGs = result.jpegs
            hasRejectedPage = true
            tones.warning()
            let text = result.issues.map(\.spoken).joined(separator: " ")
            announcer.important("\(text) Scan opnieuw, of kies Toch bewaren.")
            status = text
            engine.retry(now: ProcessInfo.processInfo.systemUptime)
            waitingForNextButton = false
            return
        }
        rejectedJPEGs = []
        hasRejectedPage = false
        save(result.jpegs)
    }

    private func save(_ jpegs: [Data]) {
        let first = pageCount + 1
        do {
            for jpeg in jpegs {
                pageCount = try store.appendPage(jpeg: jpeg, to: documentID)
            }
        } catch {
            tones.warning()
            announcer.important("Bewaren mislukt. Is je iPhone vol?")
            return
        }
        tones.success()
        let text = jpegs.count > 1 ? "Pagina \(first) en \(pageCount)" : "Pagina \(pageCount)"
        announcer.important(text)
        status = "\(text) bewaard"
    }
}

extension ScanSession: CameraControllerDelegate {
    nonisolated func camera(_ camera: CameraController, didAnalyze frame: FrameAnalysis) {
        Task { @MainActor [weak self] in self?.handle(frame) }
    }

    nonisolated func camera(_ camera: CameraController, didCapturePhoto data: Data?) {
        Task { @MainActor [weak self] in self?.didCapture(data) }
    }
}
