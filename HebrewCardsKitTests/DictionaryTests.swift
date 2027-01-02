import Foundation
import SwiftData
import Testing
@testable import HebrewCardsKit

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
    return c
}()

private func at(_ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
}

@MainActor
struct DictionaryTests {
    let dictionary: WordDictionary
    let textbook: [String]

    init() throws {
        let bundle = Bundle(for: BundleToken.self)
        let file = try #require(bundle.url(forResource: "dictionary", withExtension: "sqlite"))
        dictionary = try #require(WordDictionary(url: file))
        let url = try #require(bundle.url(forResource: "textbook", withExtension: "json"))
        textbook = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
    }

    func store(textbook: [String] = []) throws -> Store {
        Store(container: try Store.container(inMemory: true), dictionary: dictionary, textbook: textbook, day: StudyDay(calendar: calendar))
    }

    func draft(_ hebrew: String, _ ru: String) -> WordDraft {
        var d = WordDraft()
        d.hebrew = hebrew
        d.ru = ru
        return d
    }

    func words(_ store: Store) throws -> [Word] { try store.context.fetch(FetchDescriptor<Word>()) }

    // MARK: Исключения (ТЗ, раздел 12, пункт 3)

    @Test(arguments: [
        ("קיר", "стена", true), ("שולחן", "стол", true), ("מילה", "слово", true), ("שנה", "год", true), ("עיר", "город", true),
        ("מיטה", "кровать", false), ("ספה", "диван", false), ("תמונה", "картина", false), ("כדור", "мяч", false), ("עץ", "дерево", false),
        ("פרח", "цветок", false),
    ])
    func exceptions(hebrew: String, ru: String, expected: Bool) throws {
        let word = try store().add(draft(hebrew, ru))
        #expect(word.lemmaRef != nil)
        #expect(word.isException == expected)
        let lemma = try #require(word.lemmaRef.flatMap(dictionary.lemma))
        if hebrew == "פרח" { #expect(lemma.vowelChange) }
    }

    @Test func endingRuleWithoutDictionary() {
        #expect(Plural.isException(gender: .masculine, plural: "קירות") == true)
        #expect(Plural.isException(gender: .feminine, plural: "מיטות") == false)
        #expect(Plural.isException(gender: nil, plural: "קירות") == nil)
        #expect(Plural.isException(gender: .feminine, plural: "עיניים") == nil)
    }

    // MARK: Сопоставление (пункт 7)

    @Test func threeReadingsOfSefer() throws {
        let store = try store()
        let book = try store.add(draft("ספר", "книга")), barber = try store.add(draft("ספר", "парикмахер"))
        #expect(book.vocalized == "סֵפֶר")
        #expect(barber.vocalized == "סַפָּר")
        #expect(book.lemmaRef != barber.lemmaRef)
        #expect(book.plural?.vocalized == "סְפָרִים")
        // Перевод незнакомый: не угадываем.
        let unknown = try store.add(draft("ספר", "граница"))
        #expect(unknown.lemmaRef == nil)
        #expect(unknown.vocalized == nil)
    }

    @Test func duplicateThroughDictionary() throws {
        let store = try store()
        try store.add(draft("קיר", "стена"))
        #expect(throws: StoreError.duplicate) { try store.add(draft("קיר", "стена, стенка")) }
        #expect(try words(store).count == 1)
    }

    @Test func phraseAndMissingWordStayAsTyped() throws {
        let store = try store()
        #expect(try store.add(draft("יש לי שאלה", "у меня вопрос")).lemmaRef == nil)
        #expect(try store.add(draft("בלהבלה", "ерунда")).ru == ["ерунда"])
    }

    @Test func oldWordsAreFilledNotOverwritten() throws {
        let plain = Store(container: try Store.container(inMemory: true), day: StudyDay(calendar: calendar))
        var d = draft("קיר", "стена")
        d.translit = "киир"
        let word = try plain.add(d)
        #expect(word.lemmaRef == nil)
        let store = Store(container: plain.context.container, dictionary: dictionary, day: StudyDay(calendar: calendar))
        try store.linkWords()
        let same = try #require(try words(store).first)
        #expect(same.vocalized == "קִיר")
        #expect(same.plural?.plain == "קירות")
        #expect(same.translit == "киир")
        #expect(same.ru == ["стена"])
    }

    /// Поправка справочника доходит до заведённых карточек, но своё у пользователя не трогает.
    @Test func correctedFormsReachOldCards() throws {
        let store = try store()
        func add(_ day: String, _ plural: String?, _ translit: String? = nil) throws -> Word {
            let lemma = try #require(dictionary.lemmas(plain: day).first { $0.kind == .noun })
            let word = try store.add(WordDraft(lemma: lemma, dictionary: dictionary))
            word.forms = [WordForm(tag: "plural", plain: word.forms[0].plain, vocalized: plural, translit: translit)]
            return word
        }
        let empty = try add("יום שלישי", nil)
        let wrong = try add("יום שישי", "יְמֵי שִׁשְּׁי", "емэ шишй")
        let own = try add("יום שני", "יְמֵי שֵׁנִי־", "по-своему")
        let state = try #require(empty.card(.recognize)).state
        try store.refresh()
        #expect(empty.plural?.vocalized == "יְמֵי שְׁלִישִׁי" && empty.plural?.translit == "йемей шлиши")
        #expect(wrong.plural?.vocalized == "יְמֵי שִׁשִּׁי" && wrong.plural?.translit == "йемей шиши")
        #expect(own.plural?.vocalized == "יְמֵי שֵׁנִי־" && own.plural?.translit == "по-своему")
        #expect(empty.card(.recognize)?.state == state)
        #expect(empty.lemmaRef.flatMap(dictionary.lemma)?.pluralLabel == "По вторникам")
        #expect(dictionary.lemmas(plain: "קיר").first?.pluralLabel == nil)
        #expect(store.phrases(for: empty, taught: []).isEmpty)
    }

    @Test func missingNikudAndOldReadingAreRefreshed() throws {
        let store = try store()
        let outside = try store.add(draft("חוץ", "кроме")), other = try store.add(draft("איפה", "где"))
        let own = try store.add(draft("סוס", "лошадь"))
        outside.vocalized = nil
        outside.translit = nil
        other.translit = "эфо́"
        own.translit = "по-своему"
        try store.refresh()
        #expect(outside.vocalized == "חוּץ" && outside.translit == "хуц")
        #expect(other.translit == "э́йфо")
        #expect(own.translit == "по-своему")
    }

    /// Было «банки́м»: чтение формы исправлено в справочнике и доходит до заведённых карточек.
    @Test func oldFormReadingIsRefreshed() throws {
        let store = try store()
        let bank = try store.add(draft("בנק", "банк"))
        try #require(bank.plural?.translit != nil)
        for i in bank.forms.indices { bank.forms[i].translit = "банки́м" }
        try store.refresh()
        #expect(bank.plural?.translit?.precomposedStringWithCanonicalMapping == "ба́нким".precomposedStringWithCanonicalMapping)
    }

    @Test func fullSpellingComesFromDictionary() throws {
        let store = try store()
        let word = try store.add(draft("שֻׁלְחָן", "стол"))
        #expect(word.plain == "שולחן")
        #expect(word.plural?.plain == "שולחנות")
        #expect(word.plural?.translit?.isEmpty == false)
        var d = WordDraft(word: word)
        d.ru = "стол, столик"
        try store.update(word, with: d)
        #expect(word.lemmaRef != nil)
        #expect(word.plain == "שולחן")
        #expect(throws: StoreError.duplicate) { try store.add(draft("שולחן", "стол")) }
    }

    @Test func search() {
        #expect(dictionary.search("קירות").contains { $0.ru == "стена" })
        #expect(dictionary.search("קִיר").first?.ru == "стена")
        #expect(dictionary.search("стена").first?.plain == "קיר")
        #expect(dictionary.search("тмуна").contains { $0.plain == "תמונה" })
        #expect(dictionary.search("сефер").contains { $0.ru == "книга" })
        #expect(dictionary.search("' or 1=1").isEmpty)
    }

    @Test func searchTreatsYoAsYe() {
        #expect(dictionary.search("пес").contains { $0.plain == "כלב" })
        #expect(dictionary.search("пёс").contains { $0.plain == "כלב" })
    }

    // MARK: Русское слово через нейросеть

    func option(_ hebrew: String, _ vocalized: String, _ ru: String, en: [String], kind: WordKind = .noun) -> WordLookup.Option {
        WordLookup.Option(hebrew: hebrew, vocalized: vocalized, kind: kind, ru: ru, en: en)
    }

    @Test func lookupTakesHebrewFromDictionary() throws {
        let store = try store()
        let drafts = dictionary.drafts(WordLookup(options: [
            option("מקרר", "מְקָרֵר", "холодильник", en: ["fridge", "refrigerator"]),
            option("מקרר", "מְקָרֵר", "холодильник", en: ["refrigerator"]),
            option("טירה", "טִירָה", "замок (крепость)", en: ["castle"]),
            // Такого слова в справочнике нет.
            option("קרקרקר", "קַרְקַרְקָר", "холодильник", en: ["fridge"]),
        ]))
        #expect(drafts.map(\.ru) == ["холодильник", "замок (крепость)"])
        #expect(drafts.first?.hebrew == "מְקָרֵר")
        #expect(drafts.allSatisfy { $0.lemmaRef != nil && !$0.translit.isEmpty })
        let word = try store.add(try #require(drafts.first))
        #expect(word.plain == "מקרר" && word.lemmaRef == drafts.first?.lemmaRef)
        #expect(throws: StoreError.duplicate) { try store.add(drafts[0]) }
    }

    /// ספר это и книга, и парикмахер: выбирают огласовка и значение.
    @Test func lookupTellsHomographsApart() {
        let drafts = dictionary.drafts(WordLookup(options: [
            option("ספר", "סַפָּר", "парикмахер", en: ["barber", "hairdresser"]), option("ספר", "סֵפֶר", "книга", en: ["book"]),
            option("כותב", "כּוֹתֵב", "писать", en: ["to write"], kind: .verb),
        ]))
        #expect(drafts.map(\.hebrew) == ["סַפָּר", "סֵפֶר", "כּוֹתֵב"])
    }

    @Test func lookupRequest() throws {
        #expect(WordLookup.query(" холодильник ") == "холодильник")
        for bad in ["", "я", "מקרר", "123", String(repeating: "слово ", count: 20)] { #expect(WordLookup.query(bad) == nil) }
        let body = try LessonRequest.body(model: .opus, word: "замок")
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect((json["provider"] as? [String: Any])?["only"] as? [String] == ["anthropic"])
        let text = #"{"options":[{"hebrew":"טירה","vocalized":"טִירָה","kind":"noun","ru":"замок","en":["castle"]}]}"#
        let data = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
        #expect(try LessonRequest.parseLookup(data, status: 200).options.count == 1)
        #expect(throws: LessonFailure.badKey) { try LessonRequest.parseLookup(Data(), status: 401) }
    }

    // MARK: Слова сами попадают в очередь

    @Test func textbookThenFrequencyWithoutTyping() throws {
        let three = ["קיר:noun:קִיר", "ספר:noun:סֵפֶר", "תמונה:noun:תְּמוּנָה"]
        let store = try store(textbook: three)
        // Два в день: на второй день учебник кончается, и дальше идёт частотный словарь.
        for source in [[WordSource.textbook, .textbook], [.textbook, .frequency]].enumerated().flatMap({ day, s in s.map { (day + 1, $0) } }) {
            let card = try #require(try store.next(now: at(source.0)))
            #expect(card.word?.source == source.1)
            try store.markKnown(card, now: at(source.0), spread: 1)
        }
        #expect(try store.next(now: at(2)) == nil)
        #expect(try words(store).count == 4)
        #expect(try words(store).allSatisfy { !$0.ru.isEmpty && $0.verified == .llm })
    }

    /// Начинает все слова, которые дают в этот момент, и возвращает, откуда они.
    func learn(_ store: Store, now start: Date, extra: Extra = Extra()) throws -> [Bool] {
        var now = start, new: [Bool] = []
        while let card = try store.next(now: now, extra: extra), new.count < 50 {
            if card.state.status == .new, card.type == .recognize { new.append(card.word!.source.isDictionary) }
            try store.answer(card, .good, now: now)
            now += 5
        }
        return new
    }

    func addOwn(_ count: Int, to store: Store) throws {
        for i in 0..<count {
            let word = Word(kind: .noun, plain: "מילה\(i)", vocalized: nil, ru: ["слово"], source: .course, date: at(1))
            store.context.insert(word)
            store.context.insert(Card(word: word, type: .recognize))
        }
        try store.context.save()
    }

    @Test func atMostTwoDictionaryWordsPerDay() throws {
        let store = try store(textbook: textbook)
        #expect(try learn(store, now: at(1)) == [true, true])
        // Лишние слова в «Моих словах» не копятся.
        #expect(try words(store).count == 2)
        #expect(try learn(store, now: at(2)) == [true, true])
    }

    @Test func dictionaryFillsOnlyFreePlaces() throws {
        for (own, dictionary) in [(3, 2), (5, 1), (6, 0), (9, 0)] {
            let store = try store(textbook: textbook)
            try addOwn(own, to: store)
            #expect(try learn(store, now: at(1)) == Array(repeating: false, count: min(own, 6)) + Array(repeating: true, count: dictionary))
            #expect(try store.hasOwnNewWords() == (own > 6))
        }
    }

    @Test func dictionaryButtonGivesSixMore() throws {
        // Своих нет, свои закончились, свои ещё остались: по кнопке всегда шесть словарных.
        for own in [0, 6, 9] {
            let store = try store(textbook: textbook)
            try addOwn(own, to: store)
            _ = try learn(store, now: at(1))
            for press in 1...2 {
                let extra = Extra(dictionary: try store.nextDictionaryPortion(now: at(1) + Double(press) * 1800))
                #expect(try learn(store, now: at(1) + Double(press) * 1800, extra: extra) == Array(repeating: true, count: 6))
                #expect(try learn(store, now: at(1) + Double(press) * 1800 + 900, extra: extra).isEmpty)
            }
        }
    }

    @Test func dictionaryButtonDoesNotSpendLessonLimit() throws {
        let store = try store(textbook: textbook)
        #expect(try learn(store, now: at(1), extra: Extra(dictionary: 8)).count == 8)
        try addOwn(9, to: store)
        #expect(try learn(store, now: at(1) + 1800, extra: Extra(dictionary: 8)) == Array(repeating: false, count: 4))
    }

    @Test func unstartedDictionaryWordsAreDropped() throws {
        let store = try store(textbook: textbook)
        let started = try #require(try store.next(now: at(1)))
        try store.answer(started, .good, now: at(1))
        let known = try #require(try store.next(now: at(1)))
        try store.markKnown(known, now: at(1))
        let own = try store.add(draft("בלהבלה", "ерунда"))
        let waiting = store.insert(WordDraft(lemma: dictionary.frequent(limit: 3000)[2000], dictionary: dictionary), source: .frequency, now: at(1))
        waiting.verifiedRaw = Verification.llm.rawValue
        let edited = store.insert(WordDraft(lemma: dictionary.frequent(limit: 3000)[2001], dictionary: dictionary), source: .frequency, now: at(1))
        edited.verifiedRaw = Verification.user.rawValue
        try store.context.save()
        try store.dropUnstartedDictionaryWords()
        #expect(Set(try words(store).map(\.id)) == [started.word!.id, known.word!.id, own.id, edited.id])
        // Убранное слово не считается удалённым человеком и может прийти снова.
        #expect(try store.context.fetchCount(FetchDescriptor<RemovedLemma>()) == 0)
    }

    @Test func ownWordsComeFirst() throws {
        let store = try store(textbook: textbook)
        _ = try store.next(now: at(1))
        let own = try store.add(draft("קיר", "стена"), now: at(2))
        #expect(try store.next(now: at(2))?.word?.id == own.id)
    }

    @Test func textbookIsReadable() throws {
        #expect(textbook.count > 1400)
        #expect(textbook.allSatisfy { dictionary.lemma($0)?.ru != nil })
    }

    @Test func deletedWordDoesNotReturn() throws {
        let store = try store(textbook: ["קיר:noun:קִיר"])
        let word = try #require(try store.next(now: at(1))?.word)
        #expect(word.plain == "קיר")
        try store.delete(word)
        _ = try store.next(now: at(1))
        #expect(!(try words(store).contains { $0.plain == "קיר" }))
        #expect(try store.context.fetchCount(FetchDescriptor<Card>()) == 1)
    }

    @Test func editKeepsUserVersion() throws {
        let store = try store()
        let word = try store.add(draft("קיר", "стена"))
        var d = WordDraft(word: word)
        d.ru = "стенка"
        d.plural = "קירים"
        try store.update(word, with: d)
        #expect(word.ru == ["стенка"])
        #expect(word.isException == false)
        #expect(word.verified == .user)
        #expect(word.lemmaRef != nil)
    }

    // MARK: «Уже знаю» (пункт 2)

    @Test func knownDoesNotSpendLimit() throws {
        let store = try store(textbook: textbook)
        try addOwn(25, to: store)
        for _ in 0..<20 {
            let card = try #require(try store.next(now: at(1)))
            try store.markKnown(card, now: at(1))
        }
        #expect(try store.progress(now: at(1)).newWords == 0)
        #expect(try store.next(now: at(1))?.state.status == .new)
        #expect(try words(store).count == 25)
    }

    @Test func knownLadderGrowsReturnsAndUndoes() throws {
        let store = try store()
        let card = try store.add(draft("קיר", "стена")).card(.recognize)!
        let day = store.day
        func interval() -> Int { day.days(from: card.state.lastReview!, to: card.state.due!) }
        var now = at(1), logs = [try store.markKnown(card, now: at(1), spread: 1)]
        #expect(interval() == 10)
        for expected in [45, 180, 365, 365] {
            now = card.state.due! + 3600
            logs.append(try store.answer(card, .good, now: now, spread: 1))
            #expect(interval() == expected)
            #expect(card.state.status == .known)
        }
        _ = try store.undo(logs.removeLast())
        #expect(interval() == 365)
        #expect(card.state.knownStep == 3)
        let failed = try store.answer(card, .again, now: card.state.due! + 3600)
        #expect(card.state.status == .active)
        #expect(card.state.due! < card.state.lastReview! + 600)
        _ = try store.undo(failed)
        #expect(card.state.status == .known)
    }

    @Test func knownEntersAboveCurrentInterval() throws {
        let store = try store()
        let card = try store.add(draft("קיר", "стена")).card(.recognize)!
        var state = CardState()
        state.status = .active
        state.memory = Memory(stability: 20, difficulty: 5, phase: .review, step: 0)
        state.lastReview = at(1)
        state.due = store.day.start(of: at(1), plusDays: 20)
        card.state = state
        try store.markKnown(card, now: at(5), spread: 1)
        #expect(card.state.knownStep == 1)
    }

    @Test func knownIsCheckedWhenDue() throws {
        let store = try store(textbook: textbook)
        let first = try #require(try store.next(now: at(1)))
        try store.markKnown(first, now: at(1), spread: 1)
        #expect(try store.next(now: at(10))?.id != first.id)
        #expect(try store.next(now: at(11))?.id == first.id)
    }

    // MARK: Проверка «Уже знаю» (пункты 2 и 5)

    /// Слово, которое подошло к проверке.
    func known(_ hebrew: String, _ ru: String, in store: Store) throws -> Card {
        let card = try store.add(draft(hebrew, ru), now: at(1)).card(.recognize)!
        try store.markKnown(card, now: at(1), spread: 1)
        return card
    }

    @Test func wrongOptionsMatchReference() throws {
        let store = try store()
        let card = try known("עיר", "город", in: store)
        for (hebrew, ru) in [("קיר", "стена"), ("שיר", "песня"), ("קר", "холодный"), ("מחברת", "тетрадь")] {
            try store.add(draft(hebrew, ru))
        }
        let quiz = try #require(try store.quiz(for: card))
        #expect(quiz.target.plain == "עיר")
        #expect(Set(quiz.options.map(\.title)) == ["город", "стена", "песня", "холодный"])
    }

    @Test func lookalikeLettersAreCloser() {
        #expect(Similar.distance(Array("דג"), Array("רג")) == 0.5)
        #expect(Similar.distance(Array("עיר"), Array("קיר")) == 1)
        #expect(Similar.distance(Array("עיר"), Array("קר")) == 2)
    }

    /// Свой синоним и другое слово с тем же написанием в варианты не попадают.
    @Test func noSynonymsAmongOptions() throws {
        let store = try store()
        let card = try known("קיר", "стена", in: store)
        try store.add(draft("קיק", "Стена, забор"))
        let quiz = try #require(try store.quiz(for: card))
        #expect(!quiz.options.contains { $0.plain == "קיק" })
    }

    /// На каждое частое слово набирается четыре разных варианта без общих переводов.
    @Test func everyWordHasFourOptions() throws {
        let lemmas = dictionary.frequent(limit: 3000)
        for lemma in lemmas.enumerated().filter({ $0.offset % 60 == 0 }).map(\.element) where !lemma.ru!.hasPrefix("-") {
            let store = try store()
            let word = store.insert(WordDraft(lemma: lemma, dictionary: dictionary), source: .frequency, now: at(1))
            try store.markKnown(word.card(.recognize)!, now: at(1))
            let quiz = try #require(try store.quiz(for: word.card(.recognize)!))
            print("варианты \(word.plain) \(word.ru):", quiz.options.filter { $0.id != quiz.target.id }.map { "\($0.plain) \($0.title)" })
            #expect(quiz.options.count == 4)
            #expect(Set(quiz.options.map(\.plain)).count == 4)
            let all = quiz.options.flatMap { Set($0.ru.flatMap(Store.meanings)) }
            #expect(Set(all).count == all.count)
        }
    }

    @Test func rightAnswerClimbsLadder() throws {
        let store = try store()
        let card = try known("עיר", "город", in: store)
        let before = card.state
        let quiz = try #require(try store.quiz(for: card))
        let result = try store.answer(card, quiz: quiz, picked: quiz.target, now: at(11), spread: 1)
        #expect(result.isRight)
        #expect(result.days == 45)
        #expect(card.state.status == .known)
        #expect(try store.undo(result)?.state == before)
    }

    @Test func confusedWordsBothReturn() throws {
        let store = try store()
        let card = try known("עיר", "город", in: store)
        let wall = try store.add(draft("קיר", "стена")).card(.recognize)!
        wall.state.status = .active
        wall.state.memory = Memory(stability: 20, difficulty: 5, phase: .review, step: 0)
        wall.state.lastReview = at(5)
        wall.state.due = at(25)
        let before = (card.state, wall.state)
        let quiz = try #require(try store.quiz(for: card))
        let picked = try #require(quiz.options.first { $0.plain == "קיר" })
        let result = try store.answer(card, quiz: quiz, picked: picked, now: at(11))
        #expect(!result.isRight && result.bothReturn)
        #expect(card.state.status == .active)
        #expect(card.state.knownStep == nil)
        #expect(wall.state.due == at(11))
        #expect(wall.state.memory == before.1.memory)
        #expect(try store.next(now: at(11) + 5)?.id == wall.id)
        #expect(try store.undo(result)?.id == card.id)
        #expect(card.state == before.0 && wall.state == before.1)
        #expect(card.logs.count == 1)
    }

    @Test func forgottenAndUnstartedWords() throws {
        let store = try store()
        let card = try known("עיר", "город", in: store)
        let wall = try store.add(draft("קיר", "стена")).card(.recognize)!
        let quiz = try #require(try store.quiz(for: card))
        let picked = try #require(quiz.options.first { $0.plain == "קיר" })
        let result = try store.answer(card, quiz: quiz, picked: picked, now: at(11))
        #expect(!result.bothReturn)
        #expect(wall.state == CardState())
        _ = try store.undo(result)
        let forgot = try store.answer(card, quiz: quiz, picked: nil, now: at(11))
        #expect(!forgot.isRight && !forgot.bothReturn)
        #expect(card.state.status == .active)
    }

    /// Проверка только у «Уже знаю» и только у стороны иврит → русский.
    @Test func quizOnlyForKnownRecognize() throws {
        let store = try store()
        let word = try store.add(draft("עיר", "город"))
        #expect(try store.quiz(for: word.card(.recognize)!) == nil)
        let recall = Card(word: word, type: .recall)
        store.context.insert(recall)
        try store.markKnown(recall, now: at(1))
        #expect(try store.quiz(for: recall) == nil)
    }

    /// Карточка должна появляться сразу и через год занятий.
    @Test func nextIsFastWithManyWords() throws {
        let store = try store(textbook: textbook)
        for i in 0..<1000 {
            let word = Word(kind: .noun, plain: "מילה\(i)", vocalized: nil, ru: ["слово"], source: .manual, date: at(1))
            store.context.insert(word)
            let card = Card(word: word, type: .recognize)
            card.state.status = .active
            card.state.memory = Memory(stability: 5, difficulty: 5, phase: .review, step: 0)
            card.state.lastReview = at(1)
            card.state.due = at(6)
            store.context.insert(card)
        }
        try store.context.save()
        _ = try store.next(now: at(7))
        let time = try ContinuousClock().measure { _ = try store.next(now: at(7)) }
        print("next на 1000 словах: \(time)")
        #expect(time < .milliseconds(300))
        let card = try known("עיר", "город", in: store)
        let quiz = try ContinuousClock().measure { _ = try store.quiz(for: card) }
        print("next на 1000 словах, проверка: \(quiz)")
        #expect(quiz < .milliseconds(500))
    }

    /// «Ещё 6 слов»: новая порция сверх лимита, а на следующий день снова шесть.
    @Test func extraPortionGoesOverDailyLimit() throws {
        let store = try store()
        try addOwn(30, to: store)
        func learn(from start: Date, extra: Int) throws -> Int {
            var now = start, new = 0
            while let card = try store.next(now: now, extra: Extra(words: extra)), new < 50 {
                if card.state.status == .new, card.type == .recognize { new += 1 }
                try store.answer(card, .good, now: now)
                now += 60
            }
            return new
        }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(try learn(from: start, extra: 0) == Config.newWordsPerDay)
        #expect(try learn(from: start + 3600, extra: 1) == Config.newWordsPerDay)
        #expect(try learn(from: start + 7200, extra: 1) == 0)
        #expect(try learn(from: start + 86400, extra: 0) == Config.newWordsPerDay)
    }

    @Test func extraPortionLiftsCardLimit() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = StudyDay(calendar: calendar)
        let new = QueueItem(id: UUID(), type: .recognize, state: CardState(), source: .course, lessonDate: now, rank: nil, createdAt: now)
        var progress = DayProgress(seen: Set((0..<Config.cardsPerDay).map { _ in UUID() }))
        #expect(Queue.next([new], progress: progress, now: now, day: day) == nil)
        progress.extra.words = 1
        #expect(Queue.next([new], progress: progress, now: now, day: day) == new.id)
    }

    /// Шесть новых слов, и на сегодня всё: после «Помню» слово ждёт до завтра, после «Не помню» возвращается сразу.
    @Test func rememberedWordWaitsForgottenReturns() throws {
        let store = try store()
        try addOwn(6, to: store)
        var now = Date(timeIntervalSince1970: 1_800_000_000), shown: [UUID] = []
        while let card = try store.next(now: now), shown.count < 30 {
            let first = shown.isEmpty
            shown.append(card.id)
            try store.answer(card, first ? .again : .good, now: now)
            now += 5
        }
        #expect(shown.count == Config.newWordsPerDay + 1)
        #expect(shown.count { $0 == shown[0] } == 2)
        #expect(try store.next(now: now + 600) == nil)
        #expect(try store.next(now: now + 86400) != nil)
    }

    @Test func forgottenOldWordReturnsInSameSession() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = StudyDay(calendar: calendar)
        var state = CardState()
        state.status = .active
        state.memory = Memory(stability: 5, difficulty: 5, phase: .relearning, step: 0)
        state.due = now + 600
        let item = QueueItem(id: UUID(), type: .recognize, state: state, source: .course, lessonDate: now, rank: nil, createdAt: now)
        #expect(Queue.next([item], progress: DayProgress(seen: [item.id]), now: now, day: day) == item.id)
    }
}
