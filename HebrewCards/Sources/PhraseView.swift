import HebrewCardsKit
import SwiftUI

/// Ответ на вопрос фразой: согласование и почему оно такое.
struct PhraseBackView: View {
    let phrase: Phrase
    let answer: (Rating) -> Void
    @State private var speaker = Speaker()

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    Text(phrase.ru).font(.title2).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    HebrewText(phrase.hebrew, size: 50, marked: phrase.isException ? Set(0..<phrase.noun.count) : [])
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 4) {
                        if let translit = phrase.translit { Text(translit).foregroundStyle(Color.muted) }
                        if speaker.isAvailable {
                            Button { speaker.say(phrase.hebrew, reading: phrase.translit) } label: {
                                Image(systemName: "speaker.wave.1").foregroundStyle(Color.link).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Послушать")
                        }
                    }
                    if let reason = phrase.reason {
                        explanation(reason)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .background(Color.panel, in: .rect(cornerRadius: 20))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        RatingButtons(answer: answer)
    }

    private func explanation(_ reason: Phrase.Reason) -> Text {
        let gender = reason.gender == .masculine ? "мужского" : "женского"
        let name = reason.word.map { "«\($0)»" } ?? "Это слово"
        let start = Text("\(name) \(gender) рода, поэтому \(reason.stem)") + Text(reason.ending).bold()
        guard let contrary = reason.contrary else { return start + Text(".") }
        return start + Text(", хотя само слово кончается на -\(contrary).")
    }
}
