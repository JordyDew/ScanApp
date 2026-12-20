import AVFoundation
import ImageIO
import UIKit

protocol CameraControllerDelegate: AnyObject {
    /// Wordt op een achtergrondwachtrij aangeroepen.
    func camera(_ camera: CameraController, didAnalyze frame: FrameAnalysis)
    /// Wordt op een achtergrondwachtrij aangeroepen.
    func camera(_ camera: CameraController, didCapturePhoto data: Data?)
}

enum CameraError: Error {
    case noCamera
}

/// Camera, LiDAR-afstand en foto's. Alle sessiewerk gebeurt op een eigen wachtrij.
final class CameraController: NSObject {
    let session = AVCaptureSession()
    weak var delegate: CameraControllerDelegate?

    private let sessionQueue = DispatchQueue(label: "scanapp.camera.session")
    private let videoQueue = DispatchQueue(label: "scanapp.camera.video")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let depthOutput = AVCaptureDepthDataOutput()
    private var device: AVCaptureDevice?
    private let detector = DocumentDetector()
    private var bufferOrientation: CGImagePropertyOrientation = .right
    private var lastAnalysisTime: TimeInterval = 0
    private let analysisInterval: TimeInterval = 0.1

    private let depthLock = NSLock()
    private var latestDistance: Double?

    private(set) var hasLiDAR = false
    private(set) var isTorchOn = false

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func configure(useLiDAR: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    try self.configureOnQueue(useLiDAR: useLiDAR)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func configureOnQueue(useLiDAR: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        var dev: AVCaptureDevice?
        if useLiDAR {
            dev = AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back)
        }
        if dev == nil {
            dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        guard let dev else { throw CameraError.noCamera }
        device = dev

        let input = try AVCaptureDeviceInput(device: dev)
        if session.canAddInput(input) { session.addInput(input) }

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .quality
            if let maxDim = dev.activeFormat.supportedMaxPhotoDimensions.last {
                photoOutput.maxPhotoDimensions = maxDim
            }
        }

        hasLiDAR = false
        if dev.deviceType == .builtInLiDARDepthCamera,
           !dev.activeFormat.supportedDepthDataFormats.isEmpty,
           session.canAddOutput(depthOutput) {
            session.addOutput(depthOutput)
            depthOutput.isFilteringEnabled = true
            depthOutput.alwaysDiscardsLateDepthData = true
            depthOutput.setDelegate(self, callbackQueue: videoQueue)
            hasLiDAR = true
        }

        // Staand beeld: dan kan Vision zonder draaiing werken en is de foto meteen rechtop.
        if let c = videoOutput.connection(with: .video), c.isVideoRotationAngleSupported(90) {
            c.videoRotationAngle = 90
            bufferOrientation = .up
        } else {
            bufferOrientation = .right
        }
        if let c = photoOutput.connection(with: .video), c.isVideoRotationAngleSupported(90) {
            c.videoRotationAngle = 90
        }

        try dev.lockForConfiguration()
        if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
        if dev.isAutoFocusRangeRestrictionSupported { dev.autoFocusRangeRestriction = .near }
        if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
        dev.unlockForConfiguration()
    }

    func start() {
        sessionQueue.async {
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.setTorchOnQueue(false)
        }
    }

    func capturePhoto() {
        sessionQueue.async {
            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.jpeg) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            } else {
                settings = AVCapturePhotoSettings()
            }
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .balanced
            settings.flashMode = .off
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async { self.setTorchOnQueue(on) }
    }

    private func setTorchOnQueue(_ on: Bool) {
        guard let dev = device, dev.hasTorch, isTorchOn != on else { return }
        do {
            try dev.lockForConfiguration()
            if on {
                try dev.setTorchModeOn(level: 0.6)
            } else {
                dev.torchMode = .off
            }
            dev.unlockForConfiguration()
            isTorchOn = on
        } catch {
            // Lamp is niet belangrijk genoeg om de scan te stoppen.
        }
    }

    private var currentDistance: Double? {
        depthLock.lock(); defer { depthLock.unlock() }
        return latestDistance
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastAnalysisTime >= analysisInterval,
              let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysisTime = now
        let frame = detector.analyze(pb, orientation: bufferOrientation, distance: currentDistance, time: now)
        delegate?.camera(self, didAnalyze: frame)
    }
}

extension CameraController: AVCaptureDepthDataOutputDelegate {
    func depthDataOutput(_ output: AVCaptureDepthDataOutput, didOutput depthData: AVDepthData,
                         timestamp: CMTime, connection: AVCaptureConnection) {
        let converted = depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
        let map = converted.depthDataMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map)
        let rowBytes = CVPixelBufferGetBytesPerRow(map)
        var values: [Float] = []
        for dy in -2...2 {
            for dx in -2...2 {
                let x = w / 2 + dx * 2, y = h / 2 + dy * 2
                guard x >= 0, x < w, y >= 0, y < h else { continue }
                let row = (base + y * rowBytes).assumingMemoryBound(to: Float32.self)
                let v = row[x]
                if v.isFinite, v > 0 { values.append(v) }
            }
        }
        values.sort()
        let median: Double? = values.isEmpty ? nil : Double(values[values.count / 2])
        depthLock.lock()
        latestDistance = median
        depthLock.unlock()
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        delegate?.camera(self, didCapturePhoto: error == nil ? photo.fileDataRepresentation() : nil)
    }
}
