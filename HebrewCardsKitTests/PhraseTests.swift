import Foundation
import SwiftData
import Testing
@testable import HebrewCardsKit

private final class PhraseBundle {}

private func at(_ day: Int, _ hour: Int = 12) -> Date {
    StudyDay().calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
}

/// ТЗ, раздел 12, пункт 4.
@MainActor
struct PhraseTests {
    let dictionary: WordDictionary
    let store: Store

    init() throws {
        let file = try #require(Bundle(for: PhraseBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        dictionary = try #require(WordDictionary(url: file))
        store = Store(container: try Store.container(inMemory: true), dictionary: dictionary)
    }

    @discardableResult
    func add(_ hebrew: String, _ ru: String, ruPlural: String? = nil) throws -> Word {
        var draft = WordDraft()
        draft.hebrew = hebrew
        draft.ru = ru
        let word = try store.add(draft, now: at(1))
        word.ruPlural = ruPlural
        return word
    }

    /// Ответить «Помню» так, чтобы слово продержалось больше порога.
    @discardableResult
    func hold(_ word: Word, stability: Double = 6) throws -> ReviewLog {
        let card = word.card(.recognize)!
        card.state.status = .active
        card.state.memory = Memory(stability: stability, difficulty: 5, phase: .review, step: 0)
        card.state.lastReview = at(1)
        card.state.due = at(7, 4)
        return try store.answer(card, .good, now: at(7))
    }

    func teach(_ plural: String, _ ru: String) throws {
        let lesson = Lesson(date: at(1), pages: 0, text: "", now: at(1))
        store.context.insert(lesson)
        lesson.reply = LessonReply(title: "", items: [], sentences: [], phrases: [
            .init(noun: "", singular: "", plural: plural, ruSingular: "", ruPlural: ru)], notes: [])
        lesson.status = .done
        try store.save()
    }

    @Test func bigWalls() throws {
        let wall = try add("קיר", "стена")
        let phrase = try #require(store.phrases(for: wall, taught: []).first)
        #expect(phrase.ru == "большие стены")
        #expect(Hebrew.plain(phrase.hebrew) == "קירות גדולים")
        #expect(phrase.hebrew == "קִירוֹת גְּדוֹלִים")
        #expect(phrase.translit == "киро́т гдоли́м")
        #expect(phrase.isException)
        #expect(phrase.reason == .init(word: "Кир", gender: .masculine, stem: "гдол", ending: "им", contrary: "от"))
    }

    @Test func readingOfOldPluralComesFromDictionary() throws {
        let table = try add("שולחן", "стол")
        table.forms = [WordForm(tag: "plural", plain: "שלחנות", vocalized: "שֻׁלְחָנוֹת")]
        #expect(store.phrases(for: table, taught: []).first?.translit == "шулхано́т гдоли́м")
    }

    /// Согласование по роду, а не по окончанию самого слова.
    @Test func everyListedNounAgreesByGender() throws {
        var count = 0
        for lemma in dictionary.frequent(limit: 9000) where lemma.ruPlural != nil {
            count += 1
            let word = store.insert(WordDraft(lemma: lemma, dictionary: dictionary), source: .manual, now: at(1))
            let phrases = store.phrases(for: word, taught: [])
            #expect(phrases.count == lemma.adjectives.count && phrases.count >= 2, "\(lemma.ref)")
            for phrase in phrases {
                let ending = lemma.gender == .masculine ? "ים" : "ות"
                #expect(Hebrew.plain(phrase.adjective).hasSuffix(ending))
                #expect(!Hebrew.plain(phrase.noun).hasSuffix(ending), "\(lemma.ref) не исключение")
                #expect(phrase.reason?.contrary == (lemma.gender == .masculine ? "от" : "им"))
                #expect(phrase.translit != nil)
            }
        }
        #expect(count == 69)
    }

    /// Вшитые формы прилагательных совпадают со справочником.
    @Test func adjectivesMatchDictionary() {
        #expect(PhraseAdjective.all.count == 20)
        for adjective in PhraseAdjective.all {
            for (form, tag) in [(adjective.masculine, "mp"), (adjective.feminine, "fp")] {
                #expect(Hebrew.hasNikud(form.vocalized))
                #expect(dictionary.lemmas(form: form.plain).flatMap { dictionary.forms($0.ref) }.contains {
                    $0.tag == tag && $0.plain == form.plain && $0.vocalized == form.vocalized && $0.translit == form.translit
                }, "\(adjective.ru) \(tag)")
            }
        }
    }

    @Test func noRussianPluralNoPhrase() throws {
        #expect(store.phrases(for: try add("ספה", "диван"), taught: []).isEmpty)
        // Множественное осталось от другого перевода.
        #expect(store.phrases(for: try add("תמונה", "картина", ruPlural: "фотографии"), taught: []).isEmpty)
        #expect(store.phrases(for: try add("מיטה", "кровать", ruPlural: "кровати"), taught: []).map(\.ru).contains("новые кровати"))
    }

    @Test func exceptionGetsCardAtSevenDaysAndUndoTakesItBack() throws {
        let wall = try add("קיר", "стена")
        let log = try hold(wall)
        let card = try #require(wall.card(.phrase))
        #expect(card.state.due == store.day.start(of: at(7), plusDays: 1))
        #expect(try store.next(now: at(7, 13))?.id != card.id)
        // В тот же день приходит и русская сторона: сначала она, потом фраза.
        let recall = try #require(try store.next(now: at(8)))
        #expect(recall.type == .recall)
        let answer = try store.answer(recall, .good, now: at(8))
        #expect(try store.next(now: at(8))?.id == card.id)
        _ = try store.undo(answer)
        _ = try store.undo(log)
        #expect(wall.card(.phrase) == nil)
    }

    /// «Уже знаю» на слове заводит фразу и не закрывает её, а отмена убирает.
    @Test func knownWordStillAsksPhrase() throws {
        let wall = try add("קיר", "стена")
        let log = try store.markKnown(wall.card(.recognize)!, now: at(1))
        #expect(wall.card(.phrase)?.state.status == .new)
        _ = try store.undo(log)
        #expect(wall.card(.phrase) == nil)
        try store.markKnown(wall.card(.recognize)!, now: at(1))
        #expect(try store.next(now: at(2))?.type == .phrase)
        #expect(try store.progress(now: at(2)).newWords == 0)
    }

    @Test func adjectiveChangesAndUndoKeepsIt() throws {
        let wall = try add("קיר", "стена")
        try hold(wall)
        let card = wall.card(.phrase)!
        let first = try store.phrase(for: card)
        let log = try store.answer(card, .good, now: at(8))
        #expect(try store.phrase(for: card) != first)
        _ = try store.undo(log)
        #expect(try store.phrase(for: card) == first)
    }

    /// Из десяти обычных слов фразу получает одно.
    @Test func ordinaryWordsOneInTen() throws {
        let lemmas = dictionary.frequent(limit: 3000).filter { $0.kind == .noun && $0.isException == false && $0.gender != nil }.prefix(21)
        var words: [Word] = []
        for lemma in lemmas {
            let word = store.insert(WordDraft(lemma: lemma, dictionary: dictionary), source: .manual, now: at(1))
            word.ruPlural = word.ru[0]
            try hold(word)
            words.append(word)
        }
        #expect(words.enumerated().filter { $0.element.card(.phrase) != nil }.map(\.offset) == [9, 19])
    }

    @Test func teacherPhraseComesFirst() throws {
        try teach("שנים ארוכות", "долгие годы")
        let year = try add("שנה", "год")
        let phrases = store.phrases(for: year, taught: try store.taughtPhrases())
        #expect(phrases.first?.ru == "долгие годы")
        #expect(phrases.first?.hebrew == "שָׁנִים אֲרֻכּוֹת")
        #expect(phrases.first?.reason?.contrary == "им")
        #expect(phrases.count > 1)
        // Обычное слово с фразой преподавателя очереди «одно из десяти» не ждёт.
        try teach("מיטות רחבות", "широкие кровати")
        let bed = try add("מיטה", "кровать")
        try hold(bed)
        #expect(bed.card(.phrase) != nil)
        #expect(try store.phrase(for: bed.card(.phrase)!)?.ru == "широкие кровати")
    }

    /// Прочитано с ошибкой в роде: такую фразу не показывать.
    @Test func wrongAgreementIsNotTaught() throws {
        try teach("קירות גדולות", "огромные стены")
        let wall = try add("קיר", "стена")
        #expect(!store.phrases(for: wall, taught: try store.taughtPhrases()).contains { $0.ru == "огромные стены" })
    }

    @Test func wordsHeldBeforeUpdateGetPhrases() throws {
        let wall = try add("קיר", "стена"), door = try add("דלת", "дверь")
        for word in [wall, door] { word.card(.recognize)!.state.status = .known }
        try store.addMissingPhrases(now: at(3))
        try store.addMissingPhrases(now: at(3))
        #expect(wall.cards.count { $0.type == .phrase } == 1)
        #expect(door.card(.phrase) == nil)
    }

    /// Слово исправили, фразы больше нет: очередь идёт дальше.
    @Test func brokenPhraseIsSkipped() throws {
        let wall = try add("קיר", "стена")
        try hold(wall)
        wall.genderRaw = nil
        try store.save()
        #expect(try store.phrase(for: wall.card(.phrase)!) == nil)
        #expect(try store.next(now: at(8))?.type != .phrase)
    }
}
