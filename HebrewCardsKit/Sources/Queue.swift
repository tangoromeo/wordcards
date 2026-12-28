import Foundation

/// Что нужно знать о карточке, чтобы решить, показывать ли её. Без SwiftData, чтобы проверять отдельно.
public struct QueueItem: Sendable {
    public var id: UUID
    public var type: CardType
    public var state: CardState
    public var source: WordSource
    public var lessonDate: Date
    public var rank: Int?
    public var createdAt: Date
    /// Спорное слово: сначала проверка, потом учёба.
    public var needsCheck = false

    public init(id: UUID, type: CardType, state: CardState, source: WordSource, lessonDate: Date, rank: Int?, createdAt: Date) {
        self.id = id
        self.type = type
        self.state = state
        self.source = source
        self.lessonDate = lessonDate
        self.rank = rank
        self.createdAt = createdAt
    }
}

/// Что попросили сверх дневного лимита.
public struct Extra: Sendable, Equatable {
    /// Сколько раз нажали «Ещё 6 слов».
    public var words: Int
    /// До скольких словарных слов за день дойти: ставится по кнопке «Слова из словаря».
    public var dictionary: Int

    public init(words: Int = 0, dictionary: Int = 0) {
        self.words = words
        self.dictionary = dictionary
    }
}

/// Что уже сделано за учебный день.
public struct DayProgress: Sendable {
    /// Карточки, оценённые сегодня.
    public var seen: Set<UUID>
    /// Сколько новых слов начато сегодня.
    public var newWords: Int
    /// Сколько из них словарных, то есть не из уроков и не добавленных вручную.
    public var newDictionaryWords: Int
    /// Сколько словарных показано впервые сегодня: начатые и «Уже знаю».
    public var dictionaryWords: Int
    /// Сколько порций сверх лимита попросили за день.
    public var extra: Extra
    /// Прошлый сеанс, от первого ответа до последнего: его недоученные слова пропускают текущий.
    public var lastSession: ClosedRange<Date>?

    public init(seen: Set<UUID> = [], newWords: Int = 0, newDictionaryWords: Int = 0, dictionaryWords: Int = 0, extra: Extra = Extra(),
                lastSession: ClosedRange<Date>? = nil) {
        self.seen = seen
        self.newWords = newWords
        self.newDictionaryWords = newDictionaryWords
        self.dictionaryWords = dictionaryWords
        self.extra = extra
        self.lastSession = lastSession
    }

    /// `answers`: время ответов, последние первыми.
    static func lastSession(_ answers: [Date], now: Date) -> ClosedRange<Date>? {
        var later = now, end: Date?
        for date in answers {
            if later.timeIntervalSince(date) > Config.sessionPause {
                if let end { return later...end }
                end = date
            }
            later = date
        }
        return end.map { min(later, $0)...$0 }
    }

    var cardsLimit: Int { Config.cardsPerDay * (1 + extra.words + extra.dictionary / Config.newWordsPerDay) }

    private var ownWords: Int { newWords - newDictionaryWords }
    private var newWordsLimit: Int { Config.newWordsPerDay * (1 + extra.words) }

    /// Словарные, взятые по кнопке, место слов из уроков не занимают.
    var allowsOwn: Bool { ownWords + min(newDictionaryWords, Config.dictionaryWordsPerDay) < newWordsLimit }

    /// Два в день, если для них осталось место среди новых, а по кнопке сколько попросили.
    var allowsDictionary: Bool {
        dictionaryWords < extra.dictionary || dictionaryWords < Config.dictionaryWordsPerDay && allowsOwn
    }
}

public enum Queue {
    /// Следующая карточка (ТЗ, раздел 4) или nil: на сегодня всё.
    public static func next(_ items: [QueueItem], progress: DayProgress, now: Date, day: StudyDay, checksInRow: Int = 0) -> UUID? {
        let steps = items
            .filter { $0.state.status == .active && $0.state.memory?.phase != .review }
            .sorted { due($0) < due($1) }
        let fresh = steps.filter { !rests($0, progress) }
        // 1. Короткие шаги, у которых подошло время: слово уже в работе, лимит на него не действует.
        if let ready = fresh.first(where: { due($0) <= now && allowed($0, progress) }) { return ready.id }

        if progress.seen.count < progress.cardsLimit {
            // 2. Подошёл срок: сначала то, что ближе всего к забыванию.
            let tomorrow = day.start(of: now, plusDays: 1)
            let overdue = items.filter {
                $0.state.status == .active && $0.state.memory?.phase == .review && due($0) < tomorrow
            }
            if let card = overdue.min(by: { forgetting($0, now, day) < forgetting($1, now, day) }) { return card.id }

            // 3. Проверка «Уже знаю».
            let known = items.filter { $0.state.status == .known && due($0) < tomorrow }
            if let card = known.min(by: { due($0) < due($1) }) { return card.id }

            // 4. Новая сторона знакомого слова (русский → иврит), лимит новых слов не тратит.
            let sides = items.filter { $0.state.status == .new && $0.type != .recognize && due($0) <= now }
            // В один день сначала само слово, потом фраза с ним.
            if let card = sides.min(by: { (due($0), $0.type == .recall ? 0 : 1) < (due($1), $1.type == .recall ? 0 : 1) }) { return card.id }

            // 5. Новые слова: свои, потом учебник, потом частотный словарь.
            // Среди своих последний урок первым, внутри урока частые раньше.
            let new = items.filter {
                $0.state.status == .new && $0.type == .recognize
                    && ($0.source.isDictionary ? progress.allowsDictionary : progress.allowsOwn)
            }
            // Больше двух проверок подряд не показывать, если есть что учить.
            let calm = checksInRow < Config.checksInRow ? [] : new.filter { !$0.needsCheck }
            if let card = (calm.isEmpty ? new : calm).min(by: { newer($0, $1, day) }) { return card.id }
        }
        // 6. Больше нечего: слово прошлого сеанса. После «Помню» оно ждёт до завтра.
        let today = day.start(of: now)
        if let ready = steps.first(where: {
            rests($0, progress) && due($0) <= now && allowed($0, progress)
                && ($0.state.memory?.step == 0 || ($0.state.lastReview ?? .distantPast) < today)
        }) { return ready.id }
        // 7. Слово с «Не помню» можно показать чуть раньше срока. После «Помню» (шаг больше нуля) оно ждёт.
        return fresh.first { $0.state.memory?.step == 0 && due($0) <= now + Config.learnAhead && allowed($0, progress) }?.id
    }

    private static func due(_ item: QueueItem) -> Date { item.state.due ?? .distantPast }

    private static func rests(_ item: QueueItem, _ progress: DayProgress) -> Bool {
        guard let last = item.state.lastReview else { return false }
        return progress.lastSession?.contains(last) == true
    }

    private static func allowed(_ item: QueueItem, _ progress: DayProgress) -> Bool {
        progress.seen.contains(item.id) || progress.seen.count < progress.cardsLimit
    }

    private static func forgetting(_ item: QueueItem, _ now: Date, _ day: StudyDay) -> Double {
        guard let memory = item.state.memory, let last = item.state.lastReview else { return 0 }
        return FSRS.retrievability(stability: memory.stability, elapsedDays: day.days(from: last, to: now))
    }

    private static func order(_ item: QueueItem) -> Int {
        switch item.source {
        case .course, .manual: 0
        case .textbook: 1
        case .frequency: 2
        }
    }

    private static func newer(_ a: QueueItem, _ b: QueueItem, _ day: StudyDay) -> Bool {
        if order(a) != order(b) { return order(a) < order(b) }
        if order(a) == 0 {
            let (x, y) = (day.start(of: a.lessonDate), day.start(of: b.lessonDate))
            if x != y { return x > y }
        }
        if a.rank != b.rank { return (a.rank ?? .max) < (b.rank ?? .max) }
        return a.createdAt < b.createdAt
    }
}
