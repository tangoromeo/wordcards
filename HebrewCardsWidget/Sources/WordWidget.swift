import HebrewCardsKit
import SwiftUI
import WidgetKit

struct WordEntry: TimelineEntry {
    let date: Date
    let item: WidgetWords.Item?
}

struct WordProvider: TimelineProvider {
    private static let sample = WordEntry(date: .now, item: .init(card: UUID(), text: "קִיר", ru: "стена", translit: "кир"))

    func placeholder(in context: Context) -> WordEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (WordEntry) -> Void) {
        let entry = entries().first
        completion(context.isPreview && entry?.item == nil ? Self.sample : entry ?? Self.sample)
    }

    /// Одно расписание на сутки, следующее система запросит в конце.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WordEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .atEnd))
    }

    private func entries() -> [WordEntry] {
        let words = Store.appFolder.flatMap(WidgetWords.read) ?? WidgetWords(items: [])
        return words.schedule(from: .now).map { WordEntry(date: $0.date, item: $0.item) }
    }
}

struct WordView: View {
    let item: WidgetWords.Item?

    var body: some View {
        // Без подложки: любую, даже чёрную, экран блокировки рисует светлее обоев, и слово читается хуже.
        Group {
            if let item {
                VStack(alignment: .leading, spacing: -4) {
                    Text(hebrew(item.text))
                        .font(.system(size: 60, weight: .semibold))
                        .minimumScaleFactor(0.3)
                        .lineLimit(1)
                        .environment(\.layoutDirection, .rightToLeft)
                        // Над буквами в строке пустое место: оно отдано размеру слова.
                        .padding(.top, -9)
                        // Нижние огласовки не должны касаться чтения.
                        .padding(.bottom, 3)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if let translit = item.translit {
                        Text(translit)
                            .font(.system(size: 13))
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    if let ru = item.ru {
                        Text(ru)
                            .font(.system(size: 16, weight: .medium))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
            } else {
                Text("Сфотографируй страницу")
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
        .widgetURL(item?.url)
    }

    private func hebrew(_ text: String) -> AttributedString {
        var string = AttributedString(text)
        string.languageIdentifier = "he"
        return string
    }
}

@main
struct WordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "word", provider: WordProvider()) { WordView(item: $0.item) }
            .configurationDisplayName("Слово")
            .description("Слово, которое скоро забудется, с переводом. Меняется раз в час.")
            .supportedFamilies([.accessoryRectangular])
    }
}
