import Foundation
import SwiftData

public struct WordDraft: Sendable {
    public var hebrew = ""
    public var ru = ""
    public var translit = ""
    public var kind = WordKind.noun
    public var gender: Gender?
    public var plural = ""

    public init() {}

    public var isValid: Bool { Hebrew.hasLetters(hebrew) && !translations.isEmpty }

    var translations: [String] {
        ru.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

public enum StoreError: Error { case duplicate, invalid }

@MainActor
public final class Store {
    public let context: ModelContext
    public var day: StudyDay

    public init(container: ModelContainer, day: StudyDay = StudyDay()) {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.day = day
    }

    public static func container(inMemory: Bool = false, folder: URL? = nil) throws -> ModelContainer {
        let schema = Schema([Word.self, Card.self, ReviewLog.self])
        if inMemory {
            let config = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, groupContainer: .none)
            return try ModelContainer(for: schema, configurations: config)
        }
        guard let folder = folder ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Config.appGroup)
        else { throw CocoaError(.fileNoSuchFile) }
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "HebrewCards.store"))
        return try ModelContainer(for: schema, configurations: config)
    }

    // MARK: Слова

    @discardableResult
    public func add(_ draft: WordDraft, now: Date = .now) throws -> Word {
        guard draft.isValid else { throw StoreError.invalid }
        let hebrew = draft.hebrew.trimmingCharacters(in: .whitespacesAndNewlines)
        let word = Word(
            kind: draft.kind, plain: Hebrew.plain(hebrew), vocalized: Hebrew.hasNikud(hebrew) ? hebrew : nil,
            ru: draft.translations, source: .manual, date: now)
        let translit = draft.translit.trimmingCharacters(in: .whitespacesAndNewlines)
        word.translit = translit.isEmpty ? nil : translit
        if draft.kind == .noun {
            word.genderRaw = draft.gender?.rawValue
            if Hebrew.hasLetters(draft.plural) {
                let plural = draft.plural.trimmingCharacters(in: .whitespacesAndNewlines)
                word.forms = [WordForm(
                    tag: "plural", plain: Hebrew.plain(plural), vocalized: Hebrew.hasNikud(plural) ? plural : nil)]
            }
        }
        let plain = word.plain
        let same = try context.fetch(FetchDescriptor<Word>(predicate: #Predicate { $0.plain == plain }))
        if same.contains(where: { $0.uniqueKey == word.uniqueKey }) { throw StoreError.duplicate }
        context.insert(word)
        context.insert(Card(word: word, type: .recognize))
        try save()
        return word
    }

    public func hasWords() throws -> Bool { try context.fetchCount(FetchDescriptor<Word>()) > 0 }

    // MARK: Повторение

    public func next(now: Date = .now) throws -> Card? {
        let cards = try context.fetch(FetchDescriptor<Card>()).filter { $0.word != nil && $0.word?.needsCheck == nil }
        let items = cards.map { card in
            QueueItem(id: card.id, type: card.type, state: card.state, lessonDate: card.word!.lessonDate,
                      rank: card.word!.rank, createdAt: card.word!.createdAt)
        }
        let id = Queue.next(items, progress: try progress(now: now), now: now, day: day)
        return cards.first { $0.id == id }
    }

    func progress(now: Date) throws -> DayProgress {
        let start = day.start(of: now)
        let logs = try context.fetch(FetchDescriptor<ReviewLog>(predicate: #Predicate { $0.date >= start }))
        return DayProgress(
            seen: Set(logs.compactMap { $0.card?.id }),
            newWords: logs.count { $0.previous.status == .new && $0.typeRaw == CardType.recognize.rawValue })
    }

    @discardableResult
    public func answer(_ card: Card, _ rating: Rating, now: Date = .now) throws -> ReviewLog {
        let log = ReviewLog(card: card, date: now, rating: rating)
        context.insert(log)
        let elapsed = card.state.lastReview.map { day.days(from: $0, to: now) } ?? 0
        let (memory, interval) = FSRS.review(card.state.memory, rating: rating, elapsedDays: elapsed)
        var state = card.state
        state.status = .active
        state.memory = memory
        state.lastReview = now
        state.due = switch interval {
        case .minutes(let m): now + TimeInterval(m * 60)
        case .days(let d): day.start(of: now, plusDays: d)
        }
        card.state = state
        if card.type == .recognize, memory.stability >= Config.recallAppears, let word = card.word,
           word.card(.recall) == nil {
            let recall = Card(word: word, type: .recall)
            // Не сегодня: ответ только что был на экране.
            recall.state.due = day.start(of: now, plusDays: 1)
            context.insert(recall)
        }
        try save()
        return log
    }

    /// Вернуть карточку в состояние до оценки.
    public func undo(_ log: ReviewLog) throws -> Card? {
        guard let card = log.card else { return nil }
        card.state = log.previous
        context.delete(log)
        if card.type == .recognize, (card.state.memory?.stability ?? 0) < Config.recallAppears,
           let recall = card.word?.card(.recall), recall.state.status == .new {
            context.delete(recall)
        }
        try save()
        return card
    }

    private func save() throws {
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }
}

extension Word {
    private var stability: Double { card(.recognize)?.state.memory?.stability ?? 0 }
    /// Слово уже держится: на лицевой стороне без огласовок, транслит по тапу.
    public var hidesHints: Bool { stability >= Config.nikudHides }
}
