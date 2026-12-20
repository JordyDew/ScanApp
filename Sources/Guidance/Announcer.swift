import AVFoundation
import UIKit

/// Spreekt aanwijzingen uit via VoiceOver, afgeremd zodat het niet te veel praat.
/// Staat VoiceOver uit (bijvoorbeeld bij testen), dan spreekt de app zelf.
@MainActor
final class Announcer {
    var minInterval: TimeInterval = 1.5
    var repeatInterval: TimeInterval = 4

    private var lastText = ""
    private var lastTime = Date.distantPast
    private let synthesizer = AVSpeechSynthesizer()

    /// Aanwijzing tijdens het richten: alleen als er iets veranderd is en niet te vaak.
    func hint(_ text: String) {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTime)
        if text == lastText && elapsed < repeatInterval { return }
        if elapsed < minInterval { return }
        speak(text, interrupt: false)
    }

    /// Belangrijke melding (pagina bewaard, waarschuwing): meteen, onderbreekt wat bezig is.
    func important(_ text: String) {
        speak(text, interrupt: true)
    }

    private func speak(_ text: String, interrupt: Bool) {
        lastText = text
        lastTime = Date()
        if UIAccessibility.isVoiceOverRunning {
            let s = NSAttributedString(string: text, attributes: [
                .accessibilitySpeechQueueAnnouncement: NSNumber(value: !interrupt)
            ])
            UIAccessibility.post(notification: .announcement, argument: s)
        } else {
            if interrupt { synthesizer.stopSpeaking(at: .immediate) }
            let u = AVSpeechUtterance(string: text)
            u.voice = AVSpeechSynthesisVoice(language: "nl-BE") ?? AVSpeechSynthesisVoice(language: "nl-NL")
            synthesizer.speak(u)
        }
    }
}
