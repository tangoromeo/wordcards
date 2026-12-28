import Foundation
import SwiftData

/// Снимок для виджета (ТЗ, раздел 10). Базу виджет не открывает, только этот файл.
public struct WidgetWords: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var card: UUID
        /// Всегда с огласовками, если они известны.
        public var text: String
        /// Первый перевод. nil: файл записан прежней сборкой.
        public var ru: String?
        /// Чтение русскими буквами, если известно.
        public var translit: String?

        public init(card: UUID, text: String, ru: String? = nil, translit: String? = nil) {
            self.card = card
            self.text = text
            self.ru = ru
            self.translit = translit
        }

        /// Тап по виджету.
        public var url: URL { URL(string: "hebrewcards://card/\(card.uuidString)")! }
    }

    public var items: [Item]

    public init(items: [Item]) { self.items = items }

    public static func card(from url: URL) -> UUID? {
        guard url.scheme == "hebrewcards", url.host() == "card" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    static func file(_ folder: URL) -> URL { folder.appending(path: "widget.json") }

    public static func read(_ folder: URL) -> WidgetWords? {
        (try? Data(contentsOf: file(folder))).flatMap { try? JSONDecoder().decode(WidgetWords.self, from: $0) }
    }

    /// Записать, если набор изменился. Возвращает, нужно ли обновить виджет.
    public func write(_ folder: URL) throws -> Bool {
        guard Self.read(folder) != self else { return false }
        // Виджет читает файл и при заблокированном экране.
        try JSONEncoder().encode(self).write(to: Self.file(folder), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return true
    }

    /// Сутки вперёд, слово на каждый час. Место зависит только от часа, поэтому обновление посреди часа слово не меняет.
    public func schedule(from now: Date, calendar: Calendar = .current) -> [(date: Date, item: Item?)] {
        let hour = calendar.dateInterval(of: .hour, for: now)!.start
        return (0..<Config.widgetHours).map { i in
            let start = hour + Double(i) * 3600
            let place = Int((start.timeIntervalSince1970 / 3600).rounded(.down))
            return (i == 0 ? now : start, items.isEmpty ? nil : items[place % items.count])
        }
    }
}

extension Store {
    /// Слова в работе, которые ближе всего к забыванию. Словарные только если своих не хватает.
    public func widgetWords(now: Date = .now) throws -> WidgetWords {
        let type = CardType.recognize.rawValue
        let active = try context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.typeRaw == type }))
            .map { ($0, $0.state) }
            .filter { $0.1.status == .active && $0.1.memory != nil }
            .map { card, state -> (card: Card, due: Date, recall: Double) in
                let elapsed = state.lastReview.map { day.days(from: $0, to: now) } ?? 0
                let recall = FSRS.retrievability(stability: state.memory!.stability, elapsedDays: elapsed)
                return (card, state.due ?? .distantPast, recall)
            }
            .sorted { ($0.recall, $0.due) < ($1.recall, $1.due) }
        let own = active.filter { $0.card.word?.source.isDictionary == false }
        let rest = active.filter { $0.card.word?.source.isDictionary == true }
        let items = (own + rest).lazy.compactMap { item -> WidgetWords.Item? in
            guard let word = item.card.word, word.needsCheck == nil else { return nil }
            return WidgetWords.Item(card: item.card.id, text: word.vocalized ?? word.plain, ru: word.ru.first, translit: word.translit)
        }
        // Постоянный порядок: набор меняется, а оставшиеся слова не перетасовываются.
        return WidgetWords(items: items.prefix(Config.widgetWords).sorted { $0.card.uuidString < $1.card.uuidString })
    }

    /// Карточка с виджета. Пока на неё не нажали, слово могли удалить.
    public func card(_ id: UUID) throws -> Card? {
        let card = try context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.id == id })).first
        return card?.word?.needsCheck == nil && card?.word != nil ? card : nil
    }
}
