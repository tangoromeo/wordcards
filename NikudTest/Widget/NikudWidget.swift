import SwiftUI
import WidgetKit

private let words = ["קִיר", "תְּמוּנָה", "פְּרָחִים"]

struct WordEntry: TimelineEntry {
    let date: Date
    let word: String
}

struct WordProvider: TimelineProvider {
    func placeholder(in context: Context) -> WordEntry {
        WordEntry(date: .now, word: words[0])
    }

    func getSnapshot(in context: Context, completion: @escaping (WordEntry) -> Void) {
        completion(WordEntry(date: .now, word: words[1]))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WordEntry>) -> Void) {
        let start = Date.now
        let entries = (0..<36).map { i in
            WordEntry(date: start.addingTimeInterval(Double(i) * 300), word: words[i % words.count])
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct WordView: View {
    let word: String
    let size: CGFloat

    var body: some View {
        Text(word)
            .font(.system(size: size, weight: .semibold))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.layoutDirection, .rightToLeft)
            .containerBackground(.clear, for: .widget)
    }
}

struct LargeWordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "large", provider: WordProvider()) { entry in
            WordView(word: entry.word, size: 38)
        }
        .configurationDisplayName("Крупно, 38")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct SmallWordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "small", provider: WordProvider()) { entry in
            WordView(word: entry.word, size: 28)
        }
        .configurationDisplayName("Мельче, 28")
        .supportedFamilies([.accessoryRectangular])
    }
}

@main
struct NikudWidgets: WidgetBundle {
    var body: some Widget {
        LargeWordWidget()
        SmallWordWidget()
    }
}
