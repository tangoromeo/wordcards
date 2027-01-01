import AVFoundation
import HebrewCardsKit

@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "he-IL")

    var isAvailable: Bool { voice != nil }

    /// Текст с огласовками: этап 0 показал, что голос читает их верно, кроме ָ на месте «о».
    func say(_ text: String, reading: String?) {
        // Звучит и при выключенном звонке, музыку не останавливает.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: Hebrew.spoken(text, reading: reading))
        utterance.voice = voice
        utterance.rate = 0.4
        synthesizer.speak(utterance)
    }
}
