import AVFoundation

/// Korte pieptonen. Hogere toon = papier beter in beeld.
/// De audiosessie mengt met andere geluiden, zodat VoiceOver niet onderbroken wordt.
final class TonePlayer {
    var isEnabled = true

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var started = false

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func start() {
        guard !started else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
            player.play()
            started = true
        } catch {
            started = false
        }
    }

    func stop() {
        guard started else { return }
        player.stop()
        engine.stop()
        started = false
    }

    /// Geleidingstoon voor een score van 0 tot 1.
    func guide(score: Double) {
        let s = min(1, max(0, score))
        if s == 0 {
            beep(frequency: 220, duration: 0.04, volume: 0.15)
        } else {
            beep(frequency: 300 + 700 * s, duration: 0.06, volume: 0.3)
        }
    }

    /// Pagina bewaard.
    func success() {
        beep(frequency: 880, duration: 0.07, volume: 0.4)
        beep(frequency: 1320, duration: 0.09, volume: 0.4)
    }

    /// Pagina afgekeurd.
    func warning() {
        beep(frequency: 200, duration: 0.18, volume: 0.45)
        beep(frequency: 160, duration: 0.22, volume: 0.45)
    }

    /// Foto wordt genomen.
    func shutter() {
        beep(frequency: 1500, duration: 0.03, volume: 0.3)
    }

    func beep(frequency: Double, duration: Double, volume: Float) {
        guard isEnabled, started, let buffer = makeBuffer(frequency: frequency, duration: duration, volume: volume) else { return }
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    private func makeBuffer(frequency: Double, duration: Double, volume: Float) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let fade = max(1, Int(sampleRate * 0.005))
        let n = Int(frames)
        for i in 0..<n {
            var env: Float = 1
            if i < fade { env = Float(i) / Float(fade) }
            if i > n - fade { env = Float(n - i) / Float(fade) }
            data[i] = sin(Float(2 * Double.pi * frequency * Double(i) / sampleRate)) * volume * env
        }
        return buffer
    }
}
