import AVFoundation
import HebrewCardsKit

@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "he-IL")
    private static let sounds = VoiceSounds(url: Bundle.main.url(forResource: "sounds", withExtension: "tsv"))

    var isAvailable: Bool { voice != nil }

    /// Текст с огласовками: этап 0 показал, что голос читает их верно, кроме ָ на месте «о».
    func say(_ text: String, reading: String?) {
        // Звучит и при выключенном звонке, музыку не останавливает.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        synthesizer.stopSpeaking(at: .immediate)
        let speech = NSMutableAttributedString()
        for piece in Self.sounds.pieces(text, reading: reading) {
            let key = NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute)
            speech.append(NSAttributedString(string: piece.text, attributes: piece.sound.map { [key: $0] } ?? [:]))
        }
        let utterance = AVSpeechUtterance(attributedString: speech)
        utterance.voice = voice
        utterance.rate = 0.4
        synthesizer.speak(utterance)
    }
}
