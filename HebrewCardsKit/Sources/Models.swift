import Foundation
import SwiftData

public enum WordKind: String, Codable, CaseIterable, Sendable {
    case noun, adjective, verb, other, pattern
}

public enum Gender: String, Codable, Sendable { case masculine, feminine }

public enum WordSource: String, Codable, Sendable {
    case course, textbook, frequency, manual

    /// Слово добавило приложение, а не урок и не человек.
    public var isDictionary: Bool { self == .textbook || self == .frequency }
}

public enum Verification: String, Codable, Sendable { case dictionary, user, llm }

public struct WordForm: Codable, Hashable, Sendable {
    public var tag: String
    public var plain: String
    public var vocalized: String?
    public var translit: String?

    public init(tag: String, plain: String, vocalized: String? = nil, translit: String? = nil) {
        self.tag = tag
        self.plain = plain
        self.vocalized = vocalized
        self.translit = translit
    }
}

/// Спорная строка урока: причина и готовые варианты слова.
public struct NeedsCheck: Codable, Hashable, Sendable {
    public var reason: String
    public var options: [WordDraft]

    static let nikud = "В словаре другая огласовка"

    /// У строк, импортированных до появления пометок, источник огласовки виден по ссылке на статью.
    public func origin(_ option: WordDraft) -> String? {
        option.origin ?? (reason == Self.nikud ? option.lemmaRef == nil ? "Из урока" : "Из словаря" : nil)
    }
}

@Model
public final class Word {
    @Attribute(.unique) public var id: UUID
    public var kindRaw: String
    public var plain: String
    public var vocalized: String?
    public var translit: String?
    public var ru: [String]
    public var ruPlural: String?
    public var genderRaw: String?
    public var forms: [WordForm]
    /// nil: данных мало. Вычисляется кодом на этапе 2.
    public var isException: Bool?
    public var sourceRaw: String
    public var lessonDate: Date
    private var needsCheckData: Data?
    public var verifiedRaw: String
    public var examples: [String]
    @Attribute(.externalStorage) public var crop: Data?
    public var lemmaRef: String?
    public var rank: Int?
    /// Противоположность, записанная парой на уроке.
    public var antonym: String?
    /// Формы, записанные в уроке, где слово появилось: отдельных карточек у них нет (גרושה у גרוש).
    public var writtenForms: [String]?
    public var lesson: Lesson?
    /// Номер снимка в уроке.
    public var page: Int?
    public var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Card.word) public var cards: [Card] = []

    public init(kind: WordKind, plain: String, vocalized: String?, ru: [String], source: WordSource, date: Date) {
        id = UUID()
        kindRaw = kind.rawValue
        self.plain = plain
        self.vocalized = vocalized
        self.ru = ru
        forms = []
        sourceRaw = source.rawValue
        lessonDate = date
        verifiedRaw = Verification.user.rawValue
        examples = []
        createdAt = date
    }

    public var kind: WordKind { WordKind(rawValue: kindRaw) ?? .other }
    public var gender: Gender? { genderRaw.flatMap(Gender.init) }
    public var needsCheck: NeedsCheck? {
        get { needsCheckData.flatMap { try? JSONDecoder().decode(NeedsCheck.self, from: $0) } }
        set { needsCheckData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }
    public var verified: Verification { Verification(rawValue: verifiedRaw) ?? .user }
    public var source: WordSource { WordSource(rawValue: sourceRaw) ?? .manual }
    public var plural: WordForm? { forms.first { $0.tag == "plural" } }

    /// ספר это три разных слова, поэтому ключ не `plain` (ТЗ, раздел 3).
    public var uniqueKey: String { lemmaRef ?? "\(vocalized ?? plain)|\(kindRaw)" }

    public func card(_ type: CardType) -> Card? { cards.first { $0.type == type } }

    func check() throws { if let needsCheckData { _ = try JSONDecoder().decode(NeedsCheck.self, from: needsCheckData) } }

    convenience init(_ r: Archive.WordRecord) {
        self.init(kind: .other, plain: r.plain, vocalized: r.vocalized, ru: r.ru, source: .manual, date: r.lessonDate)
        id = r.id
        kindRaw = r.kind
        translit = r.translit
        ruPlural = r.ruPlural
        genderRaw = r.gender
        forms = r.forms
        isException = r.isException
        sourceRaw = r.source
        needsCheck = r.needsCheck
        verifiedRaw = r.verified
        examples = r.examples
        crop = r.crop
        lemmaRef = r.lemmaRef
        rank = r.rank
        antonym = r.antonym
        writtenForms = r.writtenForms
        page = r.page
        createdAt = r.createdAt
    }

    var record: Archive.WordRecord {
        Archive.WordRecord(
            id: id, kind: kindRaw, plain: plain, vocalized: vocalized, translit: translit, ru: ru, ruPlural: ruPlural,
            gender: genderRaw, forms: forms, isException: isException, source: sourceRaw, lessonDate: lessonDate,
            needsCheck: needsCheck, verified: verifiedRaw, examples: examples, crop: crop, lemmaRef: lemmaRef, rank: rank,
            antonym: antonym, writtenForms: writtenForms, lesson: lesson?.id, page: page, createdAt: createdAt,
            cards: cards.map(\.record).sorted { $0.type < $1.type })
    }
}

public enum CardType: String, Codable, Sendable { case recognize, recall, phrase }

public enum CardStatus: String, Codable, Sendable { case new, active, known }

/// Всё, что меняет оценка. Хранится в журнале, чтобы её отменить.
public struct CardState: Codable, Equatable, Sendable {
    public var status: CardStatus = .new
    public var memory: Memory?
    public var due: Date?
    public var lastReview: Date?
    /// Ступень лестницы «Уже знаю», только при `status == .known`.
    public var knownStep: Int?

    public init() {}

    // SwiftData падает при чтении вложенных структур, поэтому в базе лежит JSON.
    init(data: Data) { self = (try? JSONDecoder().decode(CardState.self, from: data)) ?? CardState() }
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

/// Слово из учебника или частотного словаря, которое пользователь удалил: больше не предлагать.
@Model
public final class RemovedLemma {
    @Attribute(.unique) public var ref: String

    init(ref: String) { self.ref = ref }
}

@Model
public final class Card {
    @Attribute(.unique) public var id: UUID
    public var word: Word?
    public var typeRaw: String
    private var stateData: Data
    @Relationship(deleteRule: .cascade, inverse: \ReviewLog.card) public var logs: [ReviewLog] = []

    public init(word: Word, type: CardType) {
        id = UUID()
        typeRaw = type.rawValue
        stateData = CardState().data
        self.word = word
    }

    public var state: CardState {
        get { CardState(data: stateData) }
        set { stateData = newValue.data }
    }

    public var type: CardType { CardType(rawValue: typeRaw) ?? .recognize }

    func check() throws { _ = try JSONDecoder().decode(CardState.self, from: stateData) }

    convenience init(_ r: Archive.CardRecord, word: Word) {
        self.init(word: word, type: .recognize)
        id = r.id
        typeRaw = r.type
        state = r.state
    }

    var record: Archive.CardRecord {
        Archive.CardRecord(id: id, type: typeRaw, state: state,
                           logs: logs.map(\.record).sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) })
    }
}

@Model
public final class ReviewLog {
    @Attribute(.unique) public var id: UUID
    public var card: Card?
    public var date: Date
    public var typeRaw: String
    public var ratingRaw: Int
    private var previousData: Data

    /// Отметка «Уже знаю» в `ratingRaw`: это не оценка, дневной лимит она не тратит.
    static let knownMark = 0

    init(card: Card, date: Date, rating: Int) {
        id = UUID()
        self.date = date
        typeRaw = card.typeRaw
        ratingRaw = rating
        previousData = card.state.data
        self.card = card
    }

    public var previous: CardState { CardState(data: previousData) }

    func check() throws { _ = try JSONDecoder().decode(CardState.self, from: previousData) }

    convenience init(_ r: Archive.LogRecord, card: Card) {
        self.init(card: card, date: r.date, rating: r.rating)
        id = r.id
        typeRaw = r.type
        previousData = r.previous.data
    }

    var record: Archive.LogRecord {
        Archive.LogRecord(id: id, date: date, type: typeRaw, rating: ratingRaw, previous: previous)
    }
}
