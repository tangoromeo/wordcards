import Foundation
import SwiftData

public struct WordDraft: Codable, Hashable, Sendable {
    public var hebrew = ""
    public var ru = ""
    public var translit = ""
    public var kind = WordKind.noun
    public var gender: Gender?
    public var plural = ""
    /// Статья справочника, из которой заполнено слово.
    public var lemmaRef: String?
    /// Откуда вариант в проверке спорного слова: из урока, из словаря или от модели.
    public var origin: String?

    public init() {}

    @MainActor
    public init(lemma: Lemma, dictionary: WordDictionary) {
        hebrew = lemma.vocalized ?? lemma.plain
        ru = lemma.ru ?? ""
        translit = lemma.reading ?? ""
        kind = lemma.kind
        gender = lemma.gender
        if lemma.kind == .noun, let form = dictionary.forms(lemma.ref).first(where: { $0.tag == "plural" }) {
            plural = form.vocalized ?? form.plain
        }
        lemmaRef = lemma.ref
    }

    public init(word: Word) {
        hebrew = word.vocalized ?? word.plain
        ru = word.ru.joined(separator: ", ")
        translit = word.translit ?? ""
        kind = word.kind
        gender = word.gender
        plural = word.plural.map { $0.vocalized ?? $0.plain } ?? ""
        lemmaRef = word.lemmaRef
    }

    public var isValid: Bool { Hebrew.hasLetters(hebrew) && !translations.isEmpty }

    /// Запятая внутри скобок не делит: «ты (м, ж)».
    var translations: [String] {
        var parts = [""], depth = 0
        for ch in ru {
            if ch == "(" { depth += 1 }
            if ch == ")" { depth -= 1 }
            if depth <= 0, ch == "," || ch == ";" { parts.append("") } else { parts[parts.count - 1].append(ch) }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

public enum StoreError: Error { case duplicate, invalid }

@MainActor
public final class Store {
    public let context: ModelContext
    public let dictionary: WordDictionary?
    public var day: StudyDay
    /// Слова курса, ссылки на справочник.
    private let textbook: [String]
    /// Папка со снимками уроков.
    let lessonsFolder: URL?
    /// Слово сейчас будет удалено: кто держит его или его карточку на экране, должен отпустить.
    public var willRemove: (Word) -> Void = { _ in }
    private lazy var textbookLemmas = textbook.compactMap { dictionary?.lemma($0) }
        .sorted { ($0.rank ?? .max, $0.ref) < ($1.rank ?? .max, $1.ref) }

    public init(
        container: ModelContainer, dictionary: WordDictionary? = nil, textbook: [String] = [],
        lessonsFolder: URL? = nil, day: StudyDay = StudyDay()
    ) {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.dictionary = dictionary
        self.textbook = textbook
        self.lessonsFolder = lessonsFolder
        self.day = day
    }

    public static func container(inMemory: Bool = false, folder: URL? = nil) throws -> ModelContainer {
        let schema = Schema([Word.self, Card.self, ReviewLog.self, RemovedLemma.self, Lesson.self])
        if inMemory {
            let config = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, groupContainer: .none, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: config)
        }
        guard let folder = folder ?? appFolder
        else { throw CocoaError(.fileNoSuchFile) }
        // Без .none SwiftData при праве на iCloud сам включает CloudKit и не открывает базу: в ней уникальные поля.
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "HebrewCards.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
    }

    public nonisolated static var appFolder: URL? {
        #if DEBUG
        // Тесты экрана: своя папка, настоящие карточки не трогаются.
        if let name = ProcessInfo.processInfo.environment["CARDS_TEST_FOLDER"] {
            let folder = FileManager.default.temporaryDirectory.appending(path: name)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        #endif
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Config.appGroup)
    }

    // MARK: Слова

    /// Слово, добавленное пользователем.
    @discardableResult
    public func add(_ draft: WordDraft, now: Date = .now) throws -> Word {
        guard draft.isValid else { throw StoreError.invalid }
        let word = insert(draft, source: .manual, now: now)
        // refs() считает и само слово, поэтому при готовой ссылке дубль ищет isDuplicate.
        let taken = try refs()
        let isTaken = word.lemmaRef == nil && link(word, taken: taken) == .taken
        let isCopy = try isDuplicate(word)
        if isTaken || isCopy {
            context.rollback()
            throw StoreError.duplicate
        }
        try save()
        return word
    }

    public func update(_ word: Word, with draft: WordDraft) throws {
        guard draft.isValid else { throw StoreError.invalid }
        let oldPlain = word.plain
        fill(word, from: draft)
        if word.plain != oldPlain {
            word.lemmaRef = nil
            word.rank = nil
        }
        word.verifiedRaw = Verification.user.rawValue
        word.needsCheck = nil
        updateException(word)
        if try isDuplicate(word) {
            context.rollback()
            throw StoreError.duplicate
        }
        if let lesson = word.lesson { dropPhotosIfDone(lesson) }
        try save()
    }

    public func delete(_ word: Word) throws {
        willRemove(word)
        if let ref = word.lemmaRef { context.insert(RemovedLemma(ref: ref)) }
        context.delete(word)
        try save()
    }

    /// Все слова, новые сверху.
    public func words() throws -> [Word] {
        try context.fetch(FetchDescriptor<Word>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    /// Дополнить введённые раньше слова из справочника: только пустые поля и только при уверенном совпадении.
    public func linkWords() throws {
        var taken = try refs()
        for word in try context.fetch(FetchDescriptor<Word>(predicate: #Predicate { $0.lemmaRef == nil }))
        where word.needsCheck == nil && word.kind != .pattern {
            link(word, taken: taken)
            if let ref = word.lemmaRef { taken.insert(ref) }
        }
        try save()
    }

    func insert(_ draft: WordDraft, source: WordSource, now: Date) -> Word {
        let word = Word(kind: draft.kind, plain: "", vocalized: nil, ru: [], source: source, date: now)
        fill(word, from: draft)
        word.lemmaRef = draft.lemmaRef
        word.rank = draft.lemmaRef.flatMap { dictionary?.lemma($0)?.rank }
        updateException(word)
        context.insert(word)
        context.insert(Card(word: word, type: .recognize))
        return word
    }

    /// Справочник поправили: дописать в карточки огласовки и чтение, которых там не было. Вызывается при запуске.
    /// Введённое пользователем не меняется: заменяется только пустое и то, что совпадает с прежней ошибкой справочника.
    public func refresh() throws {
        guard let dictionary else { return }
        for word in try context.fetch(FetchDescriptor<Word>()) {
            guard word.needsCheck == nil, let ref = word.lemmaRef else { continue }
            if let lemma = dictionary.lemma(ref) { refresh(word, from: lemma) }
            guard !word.forms.isEmpty else { continue }
            let known = dictionary.forms(ref)
            let forms = word.forms.map { form in
                guard let right = known.first(where: { $0.tag == form.tag && $0.plain == form.plain }) else { return form }
                var form = form
                if let vocalized = right.vocalized, form.vocalized == nil || form.vocalized == dictionary.oldVocalized(ref, form) {
                    form.vocalized = vocalized
                    form.translit = right.translit
                } else if right.translit != nil, form.vocalized == right.vocalized {
                    // Чтение формы пользователь не вводит, оно всегда из справочника.
                    form.translit = right.translit
                }
                return form
            }
            if forms != word.forms { word.forms = forms }
        }
        try save()
    }

    private func refresh(_ word: Word, from lemma: Lemma) {
        if word.vocalized == nil, word.plain == lemma.plain, let vocalized = lemma.vocalized { word.vocalized = vocalized }
        guard word.vocalized == lemma.vocalized, let reading = lemma.reading, word.translit != reading else { return }
        // Чтение модели уступает справочнику, только если тот знает ударение.
        let isModels = word.verified == .llm && reading.decomposedStringWithCanonicalMapping.unicodeScalars.contains("\u{301}")
        if word.translit == nil || word.translit == lemma.wasReading || isModels { word.translit = reading }
    }

    func fill(_ word: Word, from draft: WordDraft) {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let hebrew = clean(draft.hebrew), plural = clean(draft.plural), translit = clean(draft.translit)
        let lemma = draft.lemmaRef.flatMap { dictionary?.lemma($0) }
        // С огласовками пишут короче: שֻׁלְחָן, но שולחן. Обычное написание знает справочник.
        // Если в справочнике огласовок нет (תיירת), они от модели, а написание всё равно его.
        let isLemma = lemma.map { $0.vocalized == hebrew || $0.vocalized == nil && Hebrew.sameLetters($0.plain, hebrew) } ?? false
        word.plain = isLemma ? lemma!.plain : Hebrew.plain(hebrew)
        word.vocalized = Hebrew.hasNikud(hebrew) ? hebrew : nil
        word.ru = draft.translations
        word.kindRaw = draft.kind.rawValue
        word.translit = translit.isEmpty ? nil : translit
        word.genderRaw = draft.kind == .noun ? draft.gender?.rawValue : nil
        word.forms = []
        if draft.kind == .noun, Hebrew.hasLetters(plural) {
            var form = WordForm(tag: "plural", plain: Hebrew.plain(plural), vocalized: Hebrew.hasNikud(plural) ? plural : nil)
            let known = lemma.flatMap { dictionary?.forms($0.ref) } ?? []
            if let same = known.first(where: { $0.tag == "plural" && ($0.plain == form.plain || $0.vocalized == plural) }) {
                form.plain = same.plain
                form.translit = same.translit
            }
            word.forms = [form]
        }
    }

    private enum Link { case none, taken, linked }

    @discardableResult
    private func link(_ word: Word, taken: Set<String>) -> Link {
        guard let dictionary else { return .none }
        let meanings = Set(word.ru.flatMap(Self.meanings))
        let all = dictionary.lemmas(plain: word.plain)
        var found = all.filter { !Self.meanings($0.ru ?? "").isDisjoint(with: meanings) }
        // Русского перевода в справочнике нет, но и выбирать не из чего.
        if all.count == 1, all[0].ru == nil, all[0].kind == word.kind { found = all }
        if let vocalized = word.vocalized { found = found.filter { $0.vocalized == vocalized } }
        guard found.count == 1, let lemma = found.first else { return .none }
        if taken.contains(lemma.ref) { return .taken }
        let full = WordDraft(lemma: lemma, dictionary: dictionary)
        var draft = WordDraft(word: word)
        draft.lemmaRef = lemma.ref
        draft.kind = lemma.kind
        if word.vocalized == nil { draft.hebrew = full.hebrew }
        if draft.translit.isEmpty { draft.translit = full.translit }
        if draft.gender == nil { draft.gender = full.gender }
        if draft.plural.isEmpty { draft.plural = full.plural }
        fill(word, from: draft)
        word.lemmaRef = lemma.ref
        word.rank = lemma.rank
        updateException(word)
        return .linked
    }

    nonisolated static func meanings(_ ru: String) -> Set<String> {
        var draft = WordDraft()
        draft.ru = ru.lowercased().replacing(/\([^)]*\)/, with: "")
        return Set(draft.translations)
    }

    func updateException(_ word: Word) {
        guard word.kind == .noun, let plural = word.plural else {
            word.isException = nil
            return
        }
        if let ref = word.lemmaRef, let dictionary, let lemma = dictionary.lemma(ref), lemma.gender == word.gender,
           dictionary.forms(ref).contains(where: { $0.tag == "plural" && $0.plain == plural.plain }) {
            word.isException = lemma.isException
        } else {
            word.isException = Plural.isException(gender: word.gender, plural: plural.plain)
        }
    }

    private func isDuplicate(_ word: Word) throws -> Bool {
        let plain = word.plain, id = word.id
        let same = try context.fetch(FetchDescriptor<Word>(predicate: #Predicate { $0.plain == plain && $0.id != id }))
        return same.contains { $0.uniqueKey == word.uniqueKey || $0.vocalized == word.vocalized && $0.kindRaw == word.kindRaw }
    }

    private func refs() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<Word>()).compactMap(\.lemmaRef))
    }

    /// Добавить одно слово: из учебника, а когда он кончится, из частотного словаря.
    private func addFromDictionary(now: Date) throws {
        guard let dictionary else { return }
        let words = try context.fetch(FetchDescriptor<Word>())
        var taken = Set(words.compactMap(\.lemmaRef))
        taken.formUnion(try context.fetch(FetchDescriptor<RemovedLemma>()).map(\.ref))
        // Слово без ссылки может быть тем же самым: не показываем его дважды.
        let unlinked = Set(words.filter { $0.lemmaRef == nil }.map(\.plain))
        func isFree(_ lemma: Lemma) -> Bool { !taken.contains(lemma.ref) && !unlinked.contains(lemma.plain) }

        let fromTextbook = textbookLemmas.first(where: isFree)
        guard let lemma = fromTextbook ?? dictionary.frequent(limit: 3000).first(where: isFree) else { return }
        let word = insert(WordDraft(lemma: lemma, dictionary: dictionary), source: fromTextbook == nil ? .frequency : .textbook, now: now)
        word.verifiedRaw = Verification.llm.rawValue
        try save()
    }

    /// Убрать словарные слова, которые приложение добавило заранее, а учить их не начинали. Вызывается при запуске.
    public func dropUnstartedDictionaryWords() throws {
        for word in try context.fetch(FetchDescriptor<Word>())
        where word.source.isDictionary && word.verified != .user && word.cards.allSatisfy({ $0.state.status == .new }) {
            context.delete(word)
        }
        try save()
    }

    /// Предел для `Extra.dictionary`: ещё одна порция к уже показанным сегодня.
    public func nextDictionaryPortion(now: Date = .now) throws -> Int {
        try progress(now: now).dictionaryWords + Config.newWordsPerDay
    }

    /// Остались ли в уроках и среди добавленных вручную слова, которых ещё не было.
    public func hasOwnNewWords() throws -> Bool {
        try queue().contains { $0.state.status == .new && $0.type == .recognize && !$0.source.isDictionary }
    }

    // MARK: Повторение

    /// `checksInRow`: сколько проверок спорных слов показано подряд. `extra`: порции, которые сегодня попросили сверх лимита.
    public func next(now: Date = .now, checksInRow: Int = 0, extra: Extra = Extra()) throws -> Card? {
        var progress = try progress(now: now)
        progress.extra = extra
        var items = try queue()
        let new = items.filter { $0.state.status == .new && $0.type == .recognize }
        // Словарное слово появляется, только когда его пора показать, и по одному.
        let hasOwn = progress.allowsOwn && new.contains { !$0.source.isDictionary && !$0.needsCheck }
        if progress.allowsDictionary, !hasOwn, !new.contains(where: \.source.isDictionary) {
            try addFromDictionary(now: now)
            items = try queue()
        }
        while let id = Queue.next(items, progress: progress, now: now, day: day, checksInRow: checksInRow) {
            let card = try context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.id == id })).first
            // Слово исправили, и фразу собрать больше не из чего.
            guard let card, card.type == .phrase, try phrase(for: card) == nil else { return card }
            items.removeAll { $0.id == id }
        }
        return nil
    }

    /// Слово читается только у новых карточек: порядок остальных от него не зависит, а чтение медленное.
    private func queue() throws -> [QueueItem] {
        try context.fetch(FetchDescriptor<Card>()).compactMap { card in
            var item = QueueItem(id: card.id, type: card.type, state: card.state, source: .manual,
                                 lessonDate: .distantPast, rank: nil, createdAt: .distantPast)
            guard item.state.status == .new else { return item }
            guard let word = card.word else { return nil }
            item.needsCheck = word.needsCheck != nil
            item.source = word.source
            item.lessonDate = word.lessonDate
            item.rank = word.rank
            item.createdAt = word.createdAt
            return item
        }
    }

    func progress(now: Date) throws -> DayProgress {
        let start = day.start(of: now)
        let logs = try context.fetch(FetchDescriptor<ReviewLog>(predicate: #Predicate { $0.date >= start }))
        let rated = logs.filter { $0.ratingRaw != ReviewLog.knownMark }
        let first = logs.filter { $0.previous.status == .new && $0.typeRaw == CardType.recognize.rawValue }
        let dictionary = first.filter { $0.card?.word?.source.isDictionary == true }
        return DayProgress(
            seen: Set(rated.compactMap { $0.card?.id }),
            newWords: first.count { $0.ratingRaw != ReviewLog.knownMark },
            newDictionaryWords: dictionary.count { $0.ratingRaw != ReviewLog.knownMark },
            dictionaryWords: dictionary.count,
            lastSession: DayProgress.lastSession(try answers(200), now: now))
    }

    func answers(_ limit: Int) throws -> [Date] {
        var last = FetchDescriptor<ReviewLog>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        last.fetchLimit = limit
        return try context.fetch(last).map(\.date)
    }

    /// После паузы начинается новый сеанс, и ждавшую на экране карточку пора выбрать заново.
    public func startsSession(now: Date = .now) throws -> Bool {
        try answers(1).first.map { now.timeIntervalSince($0) > Config.sessionPause } ?? false
    }

    /// `spread`: случайный множитель срока «Уже знаю», в тестах задаётся явно.
    @discardableResult
    public func answer(_ card: Card, _ rating: Rating, now: Date = .now, spread: Double? = nil) throws -> ReviewLog {
        let log = ReviewLog(card: card, date: now, rating: rating.rawValue)
        context.insert(log)
        var state = card.state
        if state.status == .known, rating == .good {
            state = known(state, step: min((state.knownStep ?? 0) + 1, Config.knownLadder.count - 1), now: now, spread: spread)
            card.state = state
            try save()
            return log
        }
        let elapsed = state.lastReview.map { day.days(from: $0, to: now) } ?? 0
        let (memory, interval) = FSRS.review(state.memory, rating: rating, elapsedDays: elapsed)
        state.status = .active
        state.knownStep = nil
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
        if card.type == .recognize, let word = card.word { try addPhrase(to: word, now: now) }
        try save()
        return log
    }

    /// «Уже знаю»: первая ступень, которая длиннее текущего интервала.
    @discardableResult
    public func markKnown(_ card: Card, now: Date = .now, spread: Double? = nil) throws -> ReviewLog {
        let log = ReviewLog(card: card, date: now, rating: ReviewLog.knownMark)
        context.insert(log)
        let state = card.state
        let interval = if let last = state.lastReview, let due = state.due { day.days(from: last, to: due) } else { 0 }
        let step = Config.knownLadder.firstIndex { $0 > interval } ?? Config.knownLadder.count - 1
        card.state = known(state, step: step, now: now, spread: spread)
        if card.type == .recognize, let word = card.word { try addPhrase(to: word, now: now) }
        try save()
        return log
    }

    private func known(_ state: CardState, step: Int, now: Date, spread: Double?) -> CardState {
        var next = state
        next.status = .known
        next.knownStep = step
        next.lastReview = now
        let days = Double(Config.knownLadder[step]) * (spread ?? .random(in: Config.knownSpread))
        next.due = day.start(of: now, plusDays: Int(days.rounded()))
        return next
    }

    /// Вернуть карточку в состояние до оценки.
    public func undo(_ log: ReviewLog) throws -> Card? {
        guard let card = log.card else { return nil }
        card.state = log.previous
        if card.type == .recognize, let word = card.word { dropPhrase(createdBy: log, of: word) }
        context.delete(log)
        // Русская сторона заводится на день позже ответа: по сроку видно, что её завёл именно он.
        if card.type == .recognize, let recall = card.word?.card(.recall), recall.state.status == .new,
           recall.state.due == day.start(of: log.date, plusDays: 1) {
            context.delete(recall)
        }
        try save()
        return card
    }

    func save() throws {
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }
}

extension Word {
    /// Слово уже держится: на лицевой стороне без огласовок, транслит по тапу.
    public var hidesHints: Bool {
        guard let state = card(.recognize)?.state else { return false }
        return state.status == .known || (state.memory?.stability ?? 0) >= Config.nikudHides
    }

    /// Слово, как его показывают до ответа: на карточке и в виджете.
    public var front: String { hidesHints ? plain : vocalized ?? plain }
}
