import Foundation
import SwiftData

/// Прилагательное для фраз. Формы проверены вручную: фразу собирает код, а не модель (ТЗ, раздел 6).
struct PhraseAdjective: Sendable {
    struct Form: Sendable { var plain, vocalized, translit: String }

    /// Множественное по-русски: от рода не зависит.
    var ru: String
    var masculine: Form
    var feminine: Form
    /// Подходит почти к любому слову. Остальные только к тем, для которых указаны в справочнике.
    var isUniversal = false

    private init(_ ru: String, _ m: (String, String, String), _ f: (String, String, String), universal: Bool = false) {
        self.ru = ru
        masculine = Form(plain: m.0, vocalized: m.1, translit: m.2)
        feminine = Form(plain: f.0, vocalized: f.1, translit: f.2)
        isUniversal = universal
    }

    static let all: [PhraseAdjective] = [
        .init("большие", ("גדולים", "גְּדוֹלִים", "гдоли́м"), ("גדולות", "גְּדוֹלוֹת", "гдоло́т"), universal: true),
        .init("новые", ("חדשים", "חֲדָשִׁים", "хадаши́м"), ("חדשות", "חֲדָשׁוֹת", "хадашо́т"), universal: true),
        .init("красивые", ("יפים", "יָפִים", "яфи́м"), ("יפות", "יָפוֹת", "яфо́т"), universal: true),
        .init("хорошие", ("טובים", "טוֹבִים", "тови́м"), ("טובות", "טוֹבוֹת", "тово́т"), universal: true),
        .init("маленькие", ("קטנים", "קְטַנִּים", "ктани́м"), ("קטנות", "קְטַנּוֹת", "ктано́т"), universal: true),
        .init("старые", ("ישנים", "יְשָׁנִים", "ешани́м"), ("ישנות", "יְשָׁנוֹת", "ешано́т")),
        .init("плохие", ("רעים", "רָעִים", "раи́м"), ("רעות", "רָעוֹת", "рао́т")),
        .init("длинные", ("ארוכים", "אֲרֻכִּים", "аруки́м"), ("ארוכות", "אֲרֻכּוֹת", "аруко́т")),
        .init("короткие", ("קצרים", "קְצָרִים", "кцари́м"), ("קצרות", "קְצָרוֹת", "кцаро́т")),
        .init("высокие", ("גבוהים", "גְּבֹהִים", "гвоhи́м"), ("גבוהות", "גְּבֹהוֹת", "гвоhо́т")),
        .init("белые", ("לבנים", "לְבָנִים", "лэвани́м"), ("לבנות", "לְבָנוֹת", "лэвано́т")),
        .init("чёрные", ("שחורים", "שְׁחֹרִים", "шхори́м"), ("שחורות", "שְׁחֹרוֹת", "шхоро́т")),
        .init("дорогие", ("יקרים", "יְקָרִים", "екари́м"), ("יקרות", "יְקָרוֹת", "екаро́т")),
        .init("дешёвые", ("זולים", "זוֹלִים", "золи́м"), ("זולות", "זוֹלוֹת", "золо́т")),
        .init("важные", ("חשובים", "חֲשׁוּבִים", "хашуви́м"), ("חשובות", "חֲשׁוּבוֹת", "хашуво́т")),
        .init("сильные", ("חזקים", "חֲזָקִים", "хазаки́м"), ("חזקות", "חֲזָקוֹת", "хазако́т")),
        .init("молодые", ("צעירים", "צְעִירִים", "цэири́м"), ("צעירות", "צְעִירוֹת", "цэиро́т")),
        .init("горячие", ("חמים", "חַמִּים", "хами́м"), ("חמות", "חַמּוֹת", "хамо́т")),
        .init("холодные", ("קרים", "קָרִים", "кари́м"), ("קרות", "קָרוֹת", "каро́т")),
        .init("интересные", ("מעניינים", "מְעַנְיְנִים", "мэаньени́м"), ("מעניינות", "מְעַנְיְנוֹת", "мэаньено́т")),
    ]

    func form(_ gender: Gender) -> Form { gender == .masculine ? masculine : feminine }
}

/// Вопрос фразой: «большие стены» → קִירוֹת גְּדוֹלִים.
public struct Phrase: Equatable, Sendable {
    /// Почему прилагательное в этой форме.
    public struct Reason: Equatable, Sendable {
        /// Чтение слова без ударения: «Кир». nil: чтения в справочнике нет.
        public var word: String?
        public var gender: Gender
        /// Чтение прилагательного без ударения, окончание отдельно: «гдол», «им».
        public var stem, ending: String
        /// Окончание самого слова, если оно спорит с родом: «от».
        public var contrary: String?
    }

    public var ru: String
    public var noun: String
    /// Пусто, если фраза преподавателя длиннее двух слов: тогда она вся в `noun`.
    public var adjective: String
    public var translit: String?
    public var isException: Bool
    public var reason: Reason?

    public var hebrew: String { adjective.isEmpty ? noun : noun + " " + adjective }
}

/// Фразы преподавателя из уроков.
typealias TaughtPhrases = [LessonReply.Phrase]

extension Store {
    /// Фраза для карточки. nil: собрать не из чего, карточка не показывается.
    public func phrase(for card: Card) throws -> Phrase? {
        guard card.type == .phrase, let word = card.word else { return nil }
        let all = phrases(for: word, taught: try taughtPhrases())
        // Место зависит от числа ответов: прилагательное меняется от показа к показу, а отмена возвращает ту же фразу.
        return all.isEmpty ? nil : all[card.logs.count % all.count]
    }

    func taughtPhrases() throws -> TaughtPhrases {
        try context.fetch(FetchDescriptor<Lesson>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            .flatMap { $0.reply?.phrases ?? [] }
    }

    /// Сначала фразы преподавателя, потом собранные.
    func phrases(for word: Word, taught: TaughtPhrases) -> [Phrase] {
        guard word.kind == .noun, word.needsCheck == nil, let gender = word.gender else { return [] }
        let given = taught.filter { isAbout($0, word) }.compactMap { phrase($0, word, gender) }
        var out: [Phrase] = []
        for phrase in given + built(word, gender) where !out.contains(where: { $0.ru == phrase.ru }) { out.append(phrase) }
        return out
    }

    func isTaught(_ word: Word, _ taught: TaughtPhrases) -> Bool {
        guard word.kind == .noun, let gender = word.gender else { return false }
        return taught.contains { isAbout($0, word) && phrase($0, word, gender) != nil }
    }

    private func isAbout(_ phrase: LessonReply.Phrase, _ word: Word) -> Bool {
        guard let first = Hebrew.plain(phrase.plural).split(separator: " ").first, let plural = word.plural else { return false }
        return first == plural.plain
    }

    private func phrase(_ given: LessonReply.Phrase, _ word: Word, _ gender: Gender) -> Phrase? {
        guard let plural = word.plural, !given.ruPlural.isEmpty else { return nil }
        let parts = given.plural.split(separator: " ").map(String.init)
        guard parts.count > 1 else { return nil }
        let isException = word.isException == true
        guard parts.count == 2 else {
            return Phrase(ru: given.ruPlural, noun: given.plural, adjective: "", isException: isException)
        }
        let plain = Hebrew.plain(parts[1])
        // Согласовано не по роду слова: прочитано с ошибкой, учить этому нельзя.
        guard plain.hasSuffix(gender == .masculine ? "ים" : "ות") else { return nil }
        let form = PhraseAdjective.all.map { $0.form(gender) }.first { $0.plain == plain }
            ?? adjective(plain, tag: gender == .masculine ? "mp" : "fp")
        return Phrase(
            ru: given.ruPlural, noun: plural.vocalized ?? parts[0], adjective: form?.vocalized ?? parts[1],
            translit: form.flatMap { form in pluralReading(word, plural).map { "\($0) \(form.translit)" } },
            isException: isException, reason: form.map { reason(word, gender, plural, $0) })
    }

    private func adjective(_ plain: String, tag: String) -> PhraseAdjective.Form? {
        guard let dictionary else { return nil }
        let forms = dictionary.lemmas(form: plain).filter { $0.kind == .adjective }
            .flatMap { dictionary.forms($0.ref) }.filter { $0.tag == tag && $0.plain == plain }
        // Одно написание у разных слов: какое имелось в виду, неизвестно.
        guard Set(forms.map(\.vocalized)).count == 1, let form = forms.first,
              let vocalized = form.vocalized, let translit = form.translit else { return nil }
        return PhraseAdjective.Form(plain: plain, vocalized: vocalized, translit: translit)
    }

    private func built(_ word: Word, _ gender: Gender) -> [Phrase] {
        // Форм мало или число двойственное: согласование показать не на чем (ТЗ, раздел 6).
        guard let isException = word.isException, let plural = word.plural, let (ru, adjectives) = russianPlural(word) else { return [] }
        return adjectives.map { adjective in
            let form = adjective.form(gender)
            return Phrase(
                ru: "\(adjective.ru) \(ru)", noun: plural.vocalized ?? plural.plain, adjective: form.vocalized,
                translit: pluralReading(word, plural).map { "\($0) \(form.translit)" }, isException: isException,
                reason: reason(word, gender, plural, form))
        }
    }

    /// У слов, введённых до появления справочника, чтение множественного не сохранено.
    private func pluralReading(_ word: Word, _ plural: WordForm) -> String? {
        plural.translit ?? word.lemmaRef.flatMap { dictionary?.forms($0) }?.first {
            $0.tag == "plural" && ($0.plain == plural.plain || $0.vocalized != nil && $0.vocalized == plural.vocalized)
        }?.translit
    }

    /// Русское множественное и прилагательные, которые к нему подходят.
    private func russianPlural(_ word: Word) -> (String, [PhraseAdjective])? {
        func first(_ text: String) -> String? {
            var draft = WordDraft()
            draft.ru = text
            return draft.translations.first
        }
        let own = word.ruPlural.flatMap(first)
        if let lemma = word.lemmaRef.flatMap({ dictionary?.lemma($0) }), let ru = lemma.ruPlural,
           own == nil || own == ru, !Self.meanings(lemma.ru ?? "").isDisjoint(with: word.ru.flatMap(Self.meanings)) {
            // Порядок у каждого слова свой, из справочника.
            return (ru, lemma.adjectives.compactMap { name in PhraseAdjective.all.first { $0.ru == name } })
        }
        // Перевод могли исправить после урока: множественное должно быть от него же.
        guard let own, word.ru.contains(where: { $0.lowercased().prefix(2) == own.lowercased().prefix(2) }) else { return nil }
        return (own, PhraseAdjective.all.filter(\.isUniversal))
    }

    private func reason(_ word: Word, _ gender: Gender, _ plural: WordForm, _ form: PhraseAdjective.Form) -> Phrase.Reason {
        let reading = Self.unstressed(form.translit), name = word.translit.map(Self.unstressed)
        let contrary: String? = word.isException == true ? (gender == .masculine ? "от" : "им") : nil
        return Phrase.Reason(word: name.map { $0.prefix(1).uppercased() + $0.dropFirst() }, gender: gender,
                             stem: String(reading.dropLast(2)), ending: String(reading.suffix(2)), contrary: contrary)
    }

    private static func unstressed(_ text: String) -> String {
        text.decomposedStringWithCanonicalMapping.replacingOccurrences(of: "\u{301}", with: "").precomposedStringWithCanonicalMapping
    }

    // MARK: Когда появляется

    /// Слово держится: исключению и слову с фразой преподавателя хватает и «Уже знаю», обычному нужны 7 дней.
    private static func isHeld(_ state: CardState) -> Bool { (state.memory?.stability ?? 0) >= Config.phraseAppears }

    private func deservesPhrase(_ word: Word, taught: TaughtPhrases) -> Bool {
        guard let state = word.card(.recognize)?.state, Self.isHeld(state) || state.status == .known else { return false }
        return word.isException == true || isTaught(word, taught)
    }

    /// Завести карточку с фразой, если слову пора. Показывается не раньше завтрашнего дня. Базу не сохраняет.
    func addPhrase(to word: Word, now: Date) throws {
        guard word.kind == .noun, word.card(.phrase) == nil, let state = word.card(.recognize)?.state,
              Self.isHeld(state) || state.status == .known else { return }
        let taught = try taughtPhrases()
        guard !phrases(for: word, taught: taught).isEmpty else { return }
        if !deservesPhrase(word, taught: taught) {
            guard Self.isHeld(state), try isTurnOfOrdinary(taught) else { return }
        }
        insertPhrase(word, now: now)
    }

    private func insertPhrase(_ word: Word, now: Date) {
        let card = Card(word: word, type: .phrase)
        card.state.due = day.start(of: now, plusDays: 1)
        context.insert(card)
    }

    /// Обычным словам фраза достаётся одному из десяти: на них видно правило.
    private func isTurnOfOrdinary(_ taught: TaughtPhrases) throws -> Bool {
        let ordinary = try context.fetch(FetchDescriptor<Word>()).filter { word in
            word.kind == .noun && word.isException == false && word.card(.recognize).map { Self.isHeld($0.state) } == true
                && !phrases(for: word, taught: taught).isEmpty && !isTaught(word, taught)
        }
        return ordinary.count / Config.ordinaryPerPhrase > ordinary.count { $0.card(.phrase) != nil }
    }

    /// Исключения, которые дошли до порога раньше, чем появились фразы. Вызывается при запуске.
    public func addMissingPhrases(now: Date = .now) throws {
        let taught = try taughtPhrases()
        for word in try context.fetch(FetchDescriptor<Word>())
        where word.kind == .noun && word.card(.phrase) == nil && deservesPhrase(word, taught: taught)
            && !phrases(for: word, taught: taught).isEmpty {
            insertPhrase(word, now: now)
        }
        try save()
    }

    /// После отмены: карточка с фразой, которую завёл отменённый ответ.
    func dropPhrase(createdBy log: ReviewLog, of word: Word) {
        guard let phrase = word.card(.phrase), phrase.state.status == .new,
              phrase.state.due == day.start(of: log.date, plusDays: 1),
              let state = word.card(.recognize)?.state, !Self.isHeld(state), state.status != .known else { return }
        context.delete(phrase)
    }
}
