import HebrewCardsKit
import SwiftUI

/// Все формы слова, открываются по тапу с оборота.
struct FormsView: View {
    let word: Word
    let forms: [WordForm]
    @Environment(\.dismiss) private var dismiss

    private static let titles = [
        ("plural", "Множественное"), ("fs", "Она, одна"), ("mp", "Они, много"), ("fp", "Они (ж), много"),
        ("infinitive", "Инфинитив"), ("present_ms", "Он сейчас"), ("present_fs", "Она сейчас"),
        ("present_mp", "Они сейчас"), ("present_fp", "Они (ж) сейчас"),
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(Self.titles, id: \.0) { tag, title in
                    ForEach(forms.filter { $0.tag == tag }, id: \.self) { form in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title)
                                if let reading = form.translit {
                                    Text(reading).font(.subheadline).foregroundStyle(Color.muted)
                                }
                            }
                            Spacer()
                            HebrewText(form.vocalized ?? form.plain, size: 26, relativeTo: .title2).lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let url = URL(string: "https://www.pealim.com/ru/search/")?.appending(queryItems: [.init(name: "q", value: word.plain)]) {
                    Link("Открыть на pealim.com", destination: url)
                }
            }
            .navigationTitle(word.ru.first ?? "Формы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
