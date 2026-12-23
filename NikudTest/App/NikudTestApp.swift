import AVFoundation
import SwiftUI

struct Sample: Identifiable {
    let id = UUID()
    let text: String
    let expected: String
}

private let samples = [
    Sample(text: "סֵפֶר", expected: "сэ́фер, книга"),
    Sample(text: "סַפָּר", expected: "сапа́р, парикмахер"),
    Sample(text: "סִפֵּר", expected: "сипе́р, рассказал"),
    Sample(text: "ספר", expected: "без огласовок, для сравнения"),
    Sample(text: "קִירוֹת", expected: "киро́т, стены"),
    Sample(text: "חֲנוּת", expected: "хану́т, магазин"),
    Sample(text: "עוֹשֶׂה", expected: "осэ́, делает (он)"),
    Sample(text: "עוֹשָׂה", expected: "оса́, делает (она)"),
    Sample(text: "קִירוֹת גְּדוֹלִים", expected: "киро́т гдоли́м, большие стены"),
]

@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    func say(_ text: String, voice: AVSpeechSynthesisVoice?) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.4
        synthesizer.speak(utterance)
    }
}

@main
struct NikudTestApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var speaker = Speaker()
    @State private var voiceID = ""
    private let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("he") }

    var body: some View {
        List {
            Section("Голоса he: \(voices.count)") {
                if voices.isEmpty {
                    Text("Ивритских голосов нет. Скачать в настройках озвучивания iOS.")
                } else {
                    Picker("Голос", selection: $voiceID) {
                        ForEach(voices, id: \.identifier) { voice in
                            Text("\(voice.name), качество \(voice.quality.rawValue)").tag(voice.identifier)
                        }
                    }
                }
            }
            Section("Нажми и сравни") {
                ForEach(samples) { sample in
                    Button {
                        speaker.say(sample.text, voice: voices.first { $0.identifier == voiceID })
                    } label: {
                        HStack {
                            Text(sample.expected).font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Text(sample.text).font(.system(size: 30))
                        }
                    }
                    .disabled(voices.isEmpty)
                }
            }
        }
        .onAppear { voiceID = voices.first?.identifier ?? "" }
    }
}
