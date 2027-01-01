import Foundation
import SwiftData

/// Сверка прочитанного с карточками и справочником (ТЗ, раздел 7, «Решение по каждой строке»).
extension Store {
    enum Decision {
        case exists(Word)
        case add(WordDraft)
        case check(NeedsCheck)
    }

    // MARK: Урок

    public func createLesson(pages: [LessonPage], text: String? = nil, now: Date = .now) throws -> Lesson {
        let lesson = Lesson(date: pages.first?.date ?? now, pages: pages.count, text: text, now: now)
        if let folder = folder(lesson) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (i, page) in pages.enumerated() { try page.jpeg.write(to: folder.appending(path: "\(i + 1).jpg"), options: .atomic) }
        }
        context.insert(lesson)
        try save()
        return lesson
    }

    public func lessons() throws -> [Lesson] {
        try context.fetch(FetchDescriptor<Lesson>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    public func lesson(_ id: UUID) throws -> Lesson? {
        try context.fetch(FetchDescriptor<Lesson>(predicate: #Predicate { $0.id == id })).first
    }

    public func folder(_ lesson: Lesson) -> URL? { lessonsFolder?.appending(path: lesson.id.uuidString) }

    /// Снимок страницы, пока он хранится.
    public func photo(_ lesson: Lesson, page: Int) -> Data? {
        folder(lesson).flatMap { try? Data(contentsOf: $0.appending(path: "\(page).jpg")) }
    }

    public func setStatus(_ lesson: Lesson, _ status: LessonStatus, failure: LessonFailure? = nil) throws {
        lesson.status = status
        lesson.failure = failure
        try save()
    }

    /// Всё прочитанное сразу в очередь. Возвращает, сколько слов добавлено.
    @discardableResult
    public func apply(_ reply: LessonReply, to lesson: Lesson, now: Date = .now) throws -> Int {
        var words = try context.fetch(FetchDescriptor<Word>())
        var found: [String: Word] = [:]
        var added = 0
        for (index, item) in reply.items.enumerated() {
            let key = Hebrew.plain(item.hebrew)
            let date = lessonDate(item.date) ?? lesson.date
            let word: Word
            switch decide(item, words: words) {
            case .exists(let old):
                word = old
                // Слово само пришло из учебника, но ещё не начато: раз оно на уроке, оно идёт первым.
                if old.source == .textbook || old.source == .frequency, old.card(.recognize)?.state.status == .new {
                    old.sourceRaw = WordSource.course.rawValue
                    old.lessonDate = date
                }
            case .add(let draft):
                word = insert(draft, source: .course, now: now)
                word.verifiedRaw = Verification.dictionary.rawValue
            case .check(let check):
                guard var first = check.options.first else { continue }
                first.lemmaRef = nil  // Пока не выбрано, слово ни с чем не связано.
                word = insert(first, source: .course, now: now)
                word.verifiedRaw = Verification.llm.rawValue
                word.needsCheck = check
            }
            if !words.contains(where: { $0 === word }) {
                words.append(word)
                added += 1
                word.lesson = lesson
                word.page = item.page
                word.lessonDate = date
                // Порядок строк на странице: у слов одного урока время создания иначе совпадёт.
                word.createdAt = now + Double(index) / 1000
                if !item.ruPlural.isEmpty { word.ruPlural = item.ruPlural }
            }
            if word.crop == nil, let page = photo(lesson, page: item.page), let crop = LessonPage.crop(page, box: item.box) {
                word.crop = crop
                if word.lesson !== lesson { lesson.cropped.append(word.id) }
            }
            if word.lesson === lesson { noteForms(item, of: word) }
            found[key] = word
        }
        for item in reply.items where !item.opposite.isEmpty {
            guard let word = found[Hebrew.plain(item.hebrew)], word.antonym == nil else { continue }
            word.antonym = opposite(of: item, in: reply, card: found[Hebrew.plain(item.opposite)])
        }
        for sentence in reply.sentences {
            for key in Set(sentence.words.map(Hebrew.plain)) {
                if let word = found[key], !word.examples.contains(sentence.example) { word.examples.append(sentence.example) }
            }
        }
        if let date = reply.items.lazy.compactMap({ self.lessonDate($0.date) }).first { lesson.date = date }
        lesson.title = reply.title
        lesson.reply = reply
        lesson.status = .done
        lesson.failure = nil
        dropPhotosIfDone(lesson)
        try save()
        return added
    }

    /// Прочитанная форма не должна пропасть молча, даже если карточка у неё общая с начальной.
    private func noteForms(_ item: LessonReply.Item, of word: Word) {
        let ref = word.lemmaRef ?? word.needsCheck?.options.first?.lemmaRef
        let known = Set(ref.flatMap { dictionary?.forms($0) }?.map(\.plain) ?? [])
        var forms = word.writtenForms ?? []
        for form in [item.hebrewAsWritten, item.hebrew].filter({ known.contains(Hebrew.plain($0)) }) + (item.alsoWritten ?? [])
        where Hebrew.hasLetters(form) && Hebrew.plain(form) != word.plain && !forms.contains(where: { Hebrew.plain($0) == Hebrew.plain(form) }) {
            forms.append(form)
        }
        if !forms.isEmpty { word.writtenForms = forms }
    }

    /// Снимок неудачный: убрать всё, что он принёс.
    public func remove(_ lesson: Lesson) throws {
        let examples = Set(lesson.reply?.sentences.map(\.example) ?? [])
        for word in lesson.words {
            willRemove(word)
            context.delete(word)
        }
        for word in try context.fetch(FetchDescriptor<Word>()) {
            if word.examples.contains(where: examples.contains) { word.examples.removeAll(where: examples.contains) }
            if lesson.cropped.contains(word.id) { word.crop = nil }
        }
        if let folder = folder(lesson) { try? FileManager.default.removeItem(at: folder) }
        context.delete(lesson)
        try save()
    }

    // MARK: Спорное слово

    /// Один тап, и слово начинает учиться.
    public func resolve(_ word: Word, with option: WordDraft) throws {
        let lesson = word.lesson
        word.needsCheck = nil
        fill(word, from: option)
        word.lemmaRef = option.lemmaRef
        word.rank = option.lemmaRef.flatMap { dictionary?.lemma($0)?.rank }
        word.verifiedRaw = (option.origin == Self.kept ? Verification.user : option.lemmaRef == nil ? .llm : .dictionary).rawValue
        updateException(word)
        let words = try context.fetch(FetchDescriptor<Word>())
        if let old = words.first(where: { $0.id != word.id && $0.needsCheck == nil && $0.uniqueKey == word.uniqueKey }) {
            for example in word.examples where !old.examples.contains(example) { old.examples.append(example) }
            if old.crop == nil, let crop = word.crop {
                old.crop = crop
                lesson?.cropped.append(old.id)
            }
            willRemove(word)
            word.lesson = nil
            context.delete(word)
        }
        if let lesson { dropPhotosIfDone(lesson) }
        try save()
    }

    /// «Убрать» спорную или лишнюю строку. Слово не запрещается: плохо прочитано ещё не значит не нужно.
    public func discard(_ word: Word) throws {
        willRemove(word)
        let lesson = word.lesson
        word.lesson = nil
        context.delete(word)
        if let lesson { dropPhotosIfDone(lesson) }
        try save()
    }

    /// Фото хранится, пока в уроке есть непроверенные строки.
    func dropPhotosIfDone(_ lesson: Lesson) {
        guard lesson.status == .done, !lesson.words.contains(where: { $0.needsCheck != nil }), let folder = folder(lesson) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Огласовки с карточки противоположного слова, но только если она о нём: у צפונה «на север» ею была צָפוּן «скрытый».
    private func opposite(of item: LessonReply.Item, in reply: LessonReply, card: Word?) -> String {
        let plain = Hebrew.plain(item.opposite)
        let read = reply.items.first { Hebrew.plain($0.hebrew) == plain }?.vocalized ?? ""
        if let card, isOpposite(card.vocalized ?? card.plain, plain, read) { return card.vocalized ?? card.plain }
        return Hebrew.hasNikud(read) ? read : item.opposite
    }

    private func isOpposite(_ text: String, _ plain: String, _ read: String) -> Bool {
        Hebrew.sameLetters(text, plain) && !Hebrew.soundsDifferent(text, read)
    }

    /// Противоположное, взятое с чужого слова, заменить прочитанным в уроке. Вызывается при запуске.
    public func repairAntonyms() throws {
        var right: [UUID: [(plain: String, read: String, value: String)]] = [:]
        let words = try context.fetch(FetchDescriptor<Word>()).filter { $0.antonym != nil }
        for lesson in try lessons() where lesson.status == .done {
            guard let reply = lesson.reply else { continue }
            for item in reply.items where !item.opposite.isEmpty {
                let plain = Hebrew.plain(item.opposite), own = Hebrew.plain(item.hebrew)
                let read = reply.items.first { Hebrew.plain($0.hebrew) == plain }?.vocalized ?? ""
                for word in words where Hebrew.sameLetters(word.plain, own) && Meaning.overlap(item.userRu + item.ru, word.ru) {
                    right[word.id, default: []].append((plain, read, opposite(of: item, in: reply, card: nil)))
                }
            }
        }
        for word in words {
            guard let antonym = word.antonym, let known = right[word.id], let first = known.first,
                  !known.contains(where: { isOpposite(antonym, $0.plain, $0.read) }) else { continue }
            word.antonym = first.value
        }
        try save()
    }

    private static let kept = "Сейчас на карточке"

    /// Прежняя сверка иногда заводила карточку на чужое слово. Ответ модели хранится, поэтому такие карточки видно:
    /// они возвращаются на проверку с прочитанным словом, прогресс остаётся. Вызывается при запуске.
    @discardableResult
    public func recheck() throws -> [Word] {
        guard dictionary != nil else { return [] }
        var found: [Word] = []
        let words = try context.fetch(FetchDescriptor<Word>())
        for lesson in try lessons() where lesson.status == .done {
            guard let items = lesson.reply?.items.filter({ $0.kind != .pattern }) else { continue }
            let known = items.map { item in Set(candidates(item, plain: Hebrew.plain(item.hebrew)).map(\.ref)) }
            for word in lesson.words where word.needsCheck == nil && word.verified != .user {
                guard let ref = word.lemmaRef, !known.contains(where: { $0.contains(ref) }) else { continue }
                let written = Set((word.writtenForms ?? []).map(Hebrew.plain))
                guard let item = items.first(where: { written.contains(Hebrew.plain($0.hebrew)) })
                    ?? items.first(where: { Hebrew.plain($0.hebrew) == word.plain && Hebrew.soundsDifferent($0.vocalized, word.vocalized ?? "") })
                else { continue }
                let options: [WordDraft] = switch decide(item, words: words.filter { $0 !== word }) {
                case .exists(let right): [WordDraft(word: right).from("Уже есть в карточках")]
                case .add(let draft): [draft.from("Прочитано с фото")]
                case .check(let check): Array(check.options.prefix(2))
                }
                word.needsCheck = NeedsCheck(reason: "Карточка заведена на другое слово", options: distinct(options + [WordDraft(word: word).from(Self.kept)]))
                word.writtenForms = word.writtenForms?.filter { Hebrew.plain($0) != Hebrew.plain(item.hebrew) }
                found.append(word)
            }
        }
        try save()
        return found
    }

    // MARK: Решение

    func decide(_ item: LessonReply.Item, words: [Word]) -> Decision {
        let own = WordDraft(item: item), plain = Hebrew.plain(item.hebrew)
        if item.kind == .pattern {
            if let old = words.first(where: { $0.kind == .pattern && $0.plain == own.plainHebrew }) { return .exists(old) }
            return check("Конструкция с фото", [own])
        }
        let candidates = candidates(item, plain: plain)
        let agreed = candidates.filter { agrees($0, item) }
        let lemmas = agreed.isEmpty ? candidates : agreed

        if let old = existing(item, plain: plain, agreed: agreed, lemmas: lemmas, words: words) {
            return .exists(old)
        }
        let others = item.alternatives.map { option($0).from("Другое прочтение") }
        let translation = item.userRu.isEmpty ? "Перевод от модели" : "Перевод с фото"
        guard let lemma = lemmas.first else {
            return check(item.uncertain ? "Неразборчиво, и в словаре нет" : "Нет в словаре", [own.from("Прочитано моделью")] + others)
        }
        if lemmas.count > 1 {
            // Одно слово бывает разбито на статьи (ישראל: страна, имя). Если на карточке они одинаковы, выбирать не из чего.
            let options = distinct(lemmas.map { draft($0, ru: agreed.isEmpty ? [] : item.userRu, item) })
            if agreed.isEmpty || options.count > 1 { return check("Так пишутся разные слова", options) }
        }
        let full = draft(lemma, ru: [], item), mine = draft(lemma, ru: isBase(lemma, of: plain) ? item.userRu : [], item)
        // Не у всех статей есть русский перевод, тогда он от модели.
        let known = lemma.ru == nil ? "Перевод от модели" : "Перевод из словаря"
        if item.uncertain { return check("Неразборчиво", [mine.from("Прочитано моделью")] + others) }
        if Hebrew.hasNikud(item.hebrewAsWritten), let vocalized = lemma.vocalized,
           Hebrew.soundsDifferent(item.hebrewAsWritten, vocalized) {
            var written = mine
            written.hebrew = item.hebrewAsWritten
            written.lemmaRef = nil
            return check(NeedsCheck.nikud, [mine.from("Из словаря"), written.from("С фото")])
        }
        if agreed.isEmpty { return check("Перевод расходится со словарём", [
            draft(lemma, ru: own.translations, item).from(item.userCorrect ? translation : "Перевод от модели"), full.from(known),
        ]) }
        if !item.userCorrect, !item.userRu.isEmpty { return check("Перевод на фото неточный", [
            draft(lemma, ru: item.ru, item).from("Перевод поправила модель"), mine.from("Перевод с фото"),
        ]) }
        if item.userDoubt { return check("Ты сомневался", [full.from(known), mine.from(translation)]) }
        return .add(mine)
    }

    private func check(_ reason: String, _ options: [WordDraft]) -> Decision {
        .check(NeedsCheck(reason: reason, options: Array(distinct(options).prefix(3))))
    }

    private func distinct(_ options: [WordDraft]) -> [WordDraft] {
        var seen: Set<String> = []
        return options.filter { $0.isValid && seen.insert($0.hebrew + "|" + $0.ru.replacing("ё", with: "е")).inserted }
    }

    /// Статьи с этим написанием; лишние омонимы отсеиваются по части речи и огласовке.
    private func candidates(_ item: LessonReply.Item, plain: String) -> [Lemma] {
        guard let dictionary else { return [] }
        var list = dictionary.lemmas(plain: plain)
        if list.isEmpty { list = dictionary.lemmas(form: plain) }
        else if item.kind == .noun {
            let bases = plurals(list.filter { agrees($0, item) }, of: dictionary.lemmas(form: plain).filter { $0.kind == .noun && agrees($0, item) })
            if !bases.isEmpty { list = bases }
        }
        func narrow(_ keep: (Lemma) -> Bool) {
            let kept = list.filter(keep)
            if !kept.isEmpty { list = kept }
        }
        narrow { agrees($0, item) }
        narrow { $0.kind == item.kind }
        if Hebrew.hasNikud(item.hebrewAsWritten) { narrow { $0.vocalized.map { !Hebrew.conflicts(item.hebrewAsWritten, $0) } ?? false } }
        narrow { $0.vocalized.map { !Hebrew.conflicts(item.vocalized, $0) } ?? false }
        narrow { $0.ru != nil }
        return list.filter { isSame($0, item, plain: plain) }
    }

    /// Похожее написание ещё не то же слово. Без этой проверки писательнице (סופרת) доставались огласовки глагола «считает»,
    /// а שלו «его» превращалось в имя Шалев.
    private func isSame(_ lemma: Lemma, _ item: LessonReply.Item, plain: String) -> Bool {
        let isAgreed = agrees(lemma, item)
        // Модель назвала начальной форму другого слова: это оно, только если сошлись и перевод, и часть речи.
        guard isBase(lemma, of: plain) else { return isAgreed && lemma.kind == item.kind }
        if isAgreed { return true }
        return lemma.kind == item.kind && !(lemma.vocalized.map { Hebrew.soundsDifferent(item.vocalized, $0) } ?? false)
    }

    /// У נשים в Викисловаре своя статья «женщины», но учить надо אישה. Отдельным слово остаётся,
    /// если значит другое (שירותים «туалет») или то же самое в том же числе (אלוהים «Бог»).
    private func plurals(_ own: [Lemma], of bases: [Lemma]) -> [Lemma] {
        bases.filter { base in
            own.allSatisfy { lemma in
                guard let ru = lemma.ru else { return true }
                guard let baseRu = base.ru else { return false }
                return Meaning.overlap([ru], [baseRu]) && !Meaning.same([ru], [baseRu])
            }
        }
    }

    private func agrees(_ lemma: Lemma, _ item: LessonReply.Item) -> Bool {
        // Своему переводу верим больше: если он есть и верен, сверяем и его, и перевод модели.
        let ru = lemma.ru.map { [$0] } ?? []
        return Meaning.overlap(item.userRu + item.ru, ru) || Meaning.overlap(item.en, lemma.en)
    }

    private func existing(_ item: LessonReply.Item, plain: String, agreed: [Lemma], lemmas: [Lemma], words: [Word]) -> Word? {
        func overlaps(_ word: Word) -> Bool { Meaning.overlap(item.userRu + item.ru, word.ru) }
        let sure = Set(agreed.map(\.ref)), refs = Set(lemmas.map(\.ref))
        if let old = words.first(where: { $0.lemmaRef.map(sure.contains) ?? false }) { return old }
        // Со словарём перевод не сошёлся, но такой уже выбран на карточке.
        if let old = words.first(where: { ($0.lemmaRef.map(refs.contains) ?? false) && overlaps($0) }) { return old }
        return words.first { $0.lemmaRef == nil && $0.plain == plain && overlaps($0) }
    }

    private func draft(_ lemma: Lemma, ru: [String], _ item: LessonReply.Item) -> WordDraft {
        guard let dictionary else { return WordDraft(item: item) }
        var draft = WordDraft(lemma: lemma, dictionary: dictionary)
        if !ru.isEmpty { draft.ru = ru.joined(separator: ", ") }
        if draft.ru.isEmpty { draft.ru = item.ru.joined(separator: ", ") }
        if lemma.vocalized == nil, Hebrew.hasNikud(item.vocalized), Hebrew.sameLetters(lemma.plain, item.vocalized) {
            draft.hebrew = item.vocalized
            draft.translit = item.translit
        }
        // У женских форм (סופרת) в справочнике нет ни перевода, ни множественного.
        if draft.plural.isEmpty, lemma.ru == nil, lemma.kind == .noun { draft.plural = item.plural }
        return draft
    }

    /// Записана начальная форма, а не другая: к ארוך перевод «длинные» уже не подходит.
    private func isBase(_ lemma: Lemma, of plain: String) -> Bool {
        dictionary?.lemmas(plain: plain).contains { $0.ref == lemma.ref } ?? true
    }

    private func option(_ reading: LessonReply.Reading) -> WordDraft {
        let lemma = dictionary?.lemmas(plain: Hebrew.plain(reading.hebrew)).first {
            Meaning.overlap([reading.ru], $0.ru.map { [$0] } ?? [])
        }
        var draft = WordDraft()
        if let lemma, let dictionary { draft = WordDraft(lemma: lemma, dictionary: dictionary) } else {
            draft.hebrew = reading.hebrew
            draft.kind = .other
        }
        draft.ru = reading.ru
        return draft
    }

    private func lessonDate(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = day.calendar
        format.timeZone = day.calendar.timeZone
        format.dateFormat = "yyyy-MM-dd HH"
        return format.date(from: text + " 12")
    }
}

extension WordDraft {
    init(item: LessonReply.Item) {
        self.init()
        hebrew = item.vocalized.isEmpty ? item.hebrew : item.vocalized
        ru = (item.userRu.isEmpty || !item.userCorrect ? item.ru : item.userRu).joined(separator: ", ")
        translit = item.translit
        kind = item.kind
        gender = Gender(rawValue: item.gender)
        plural = item.kind == .noun ? item.plural : ""
    }

    var plainHebrew: String { Hebrew.plain(hebrew) }

    func from(_ origin: String) -> WordDraft {
        var draft = self
        draft.origin = origin
        return draft
    }
}

/// Совпадают ли переводы по смыслу. Грубо: общее слово с точностью до окончания.
enum Meaning {
    static func overlap(_ a: [String], _ b: [String]) -> Bool {
        let (x, y) = (a.flatMap(parts), b.flatMap(parts))
        return x.contains { p in y.contains { q in p == q || p.contains { s in q.contains { same(s, $0) } } } }
    }

    /// Есть перевод, совпавший буква в букву.
    static func same(_ a: [String], _ b: [String]) -> Bool {
        let y = b.flatMap(parts)
        return a.flatMap(parts).contains { y.contains($0) }
    }

    private static let skipped: Set<String> = ["the", "and", "for", "что", "кто", "для", "как", "или", "это", "быть", "ся", "someone", "something"]

    private static func parts(_ text: String) -> [[String]] {
        text.lowercased().replacing("ё", with: "е").replacing(/\([^)]*\)/, with: "")
            .split(whereSeparator: { ",;/".contains($0) })
            .map { $0.split(whereSeparator: { !$0.isLetter }).map(String.init) }
            .filter { !$0.isEmpty }
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        let short = min(a.count, b.count)
        guard short > 2, !skipped.contains(a) else { return false }
        return a == b || short >= 5 && a.commonPrefix(with: b).count >= max(4, short - 2)
    }
}
