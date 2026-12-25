import Foundation
import SwiftData
import Testing
@testable import HebrewCardsKit

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
    return c
}()

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute))!
}

@MainActor
struct StoreTests {
    let store: Store

    init() throws {
        store = Store(container: try Store.container(inMemory: true), day: StudyDay(calendar: calendar))
    }

    @discardableResult
    func add(_ hebrew: String, _ ru: String = "слово", at date: Date = at(1, 10)) throws -> Word {
        var draft = WordDraft()
        draft.hebrew = hebrew
        draft.ru = ru
        return try store.add(draft, now: date)
    }

    /// Разные слова из букв алфавита.
    func addMany(_ count: Int, at date: Date = at(1, 10)) throws -> [Word] {
        let letters = Array("אבגדהוזחטיכלמנסעפצקרשת")
        return try (0..<count).map { try add("\(letters[$0 / 22])\(letters[$0 % 22])ש", at: date + Double($0)) }
    }

    func setReview(_ word: Word, stability: Double, last: Date, due: Date) {
        var state = CardState()
        state.status = .active
        state.memory = Memory(stability: stability, difficulty: 5, phase: .review, step: 0)
        state.lastReview = last
        state.due = due
        word.card(.recognize)!.state = state
    }

    /// Пройти весь день, отвечая «Помню» и возвращаясь через 10 минут за вторым показом новых слов. Возвращает показанные карточки по порядку.
    func finishDay(from start: Date) throws -> [Card] {
        var now = start, shown: [Card] = []
        while true {
            if try store.next(now: now) == nil { now += 600 }
            guard let card = try store.next(now: now) else { break }
            shown.append(card)
            try store.answer(card, .good, now: now)
            now += 10
            try #require(shown.count < 500)
        }
        return shown
    }

    // MARK: Ввод

    @Test func nikudIsSplitFromPlain() throws {
        let word = try add("קִיר", "стена, стенка")
        #expect(word.plain == "קיר")
        #expect(word.vocalized == "קִיר")
        #expect(word.ru == ["стена", "стенка"])
        #expect(try add("בית").vocalized == nil)
    }

    @Test func sameSpellingDifferentWords() throws {
        try add("סֵפֶר", "книга")
        try add("סַפָּר", "парикмахер")
        #expect(throws: StoreError.duplicate) { try add("סֵפֶר", "книжка") }
        #expect(try store.context.fetchCount(FetchDescriptor<Word>()) == 2)
    }

    @Test func rejectsEmptyAndNonHebrew() {
        #expect(throws: StoreError.invalid) { try add("kir") }
        #expect(throws: StoreError.invalid) { try add("קיר", " , ") }
    }

    @Test func survivesReopenFromDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var draft = WordDraft()
        draft.hebrew = "קִיר"
        draft.ru = "стена"
        draft.plural = "קִירוֹת"
        let saved: CardState
        do {
            let first = Store(container: try Store.container(folder: folder), day: StudyDay(calendar: calendar))
            let card = try first.add(draft, now: at(1, 10)).card(.recognize)!
            try first.answer(card, .good, now: at(1, 12))
            saved = card.state
        }
        let second = Store(container: try Store.container(folder: folder), day: StudyDay(calendar: calendar))
        let word = try #require(try second.context.fetch(FetchDescriptor<Word>()).first)
        #expect(word.plural?.vocalized == "קִירוֹת")
        #expect(word.card(.recognize)?.state == saved)
        let log = try #require(try second.context.fetch(FetchDescriptor<ReviewLog>()).first)
        #expect(try second.undo(log)?.state == CardState())
    }

    // MARK: Очередь

    @Test func sixNewWordsPerDay() throws {
        _ = try addMany(10)
        let shown = try finishDay(from: at(1, 12))
        #expect(Set(shown.map(\.id)).count == 6)
        #expect(try store.next(now: at(1, 23)) == nil)
        #expect(try store.next(now: at(2, 3)) == nil)  // до 4:00 ещё вчера
        #expect(try store.next(now: at(2, 5)) != nil)
    }

    @Test func latestLessonFirstThenFrequent() throws {
        let old = try add("ישן", at: at(1, 10))
        let rare = try add("נדיר", at: at(3, 10))
        let common = try add("נפוץ", at: at(3, 11))
        rare.rank = 900
        common.rank = 5
        let order = try finishDay(from: at(3, 12)).compactMap(\.word?.id)
        #expect(order.reduce(into: [UUID]()) { if !$0.contains($1) { $0.append($1) } } == [common.id, rare.id, old.id])
    }

    @Test func closestToForgettingFirst() throws {
        let strong = try add("חזק"), weak = try add("חלש")
        setReview(strong, stability: 30, last: at(1, 10), due: at(10, 4))
        setReview(weak, stability: 3, last: at(1, 10), due: at(11, 4))
        #expect(try store.next(now: at(12, 10))?.word?.id == weak.id)
    }

    @Test func afterBreakFortyCardsNoMore() throws {
        for word in try addMany(60) { setReview(word, stability: 5, last: at(1, 10), due: at(6, 4)) }
        try add("חדש", at: at(20, 9))
        let shown = try finishDay(from: at(20, 10))
        #expect(Set(shown.map(\.id)).count == 40)
        #expect(!(try finishDay(from: at(21, 10))).isEmpty)
    }

    @Test func forgottenReturnsSameDay() throws {
        let a = try add("אבא"), b = try add("אמא")
        let now = at(1, 12)
        let first = try #require(try store.next(now: now))
        #expect(first.word?.id == a.id)
        try store.answer(first, .again, now: now)
        #expect(try store.next(now: now + 5)?.word?.id == b.id)
        #expect(try store.next(now: now + 61)?.word?.id == a.id)
    }

    @Test func dueAllDayNotOnlyAtExactHour() throws {
        let word = try add("ערב")
        _ = try finishDay(from: at(1, 21))
        let due = try #require(word.card(.recognize)?.state.due)
        #expect(calendar.component(.hour, from: due) == 4)
        #expect(try store.next(now: due + 60)?.word?.id == word.id)
    }

    @Test func eveningToMorningIsOneDay() {
        let day = StudyDay(calendar: calendar)
        #expect(day.days(from: at(1, 22), to: at(2, 9)) == 1)
        #expect(day.days(from: at(1, 22), to: at(2, 2)) == 0)
    }

    /// Спорное слово приходит на проверку, но в лимит карточек и новых слов не идёт.
    @Test func wordToCheckIsAskedFirst() throws {
        let word = try add("ספק")
        word.needsCheck = NeedsCheck(reason: "два чтения", options: [])
        #expect(try store.next(now: at(1, 12))?.word?.needsCheck != nil)
        #expect(try store.progress(now: at(1, 12)).newWords == 0)
    }

    // MARK: Пороги и отмена

    @Test func recallAppearsAtThresholdNextDay() throws {
        let word = try add("קיר")
        setReview(word, stability: 15, last: at(1, 10), due: at(15, 4))
        #expect(!word.hidesHints)
        let log = try store.answer(word.card(.recognize)!, .good, now: at(16, 10))
        #expect(word.card(.recognize)!.state.memory!.stability >= 30)
        #expect(word.hidesHints)
        #expect(word.card(.recall) != nil)
        #expect(try store.next(now: at(16, 11)) == nil)
        #expect(try store.next(now: at(17, 10))?.type == .recall)
        _ = try store.undo(log)
        #expect(word.card(.recall) == nil)
    }

    /// Порог 7 дней (решение пользователя 2026-12-25).
    @Test func recallThresholdIsSevenDays() throws {
        #expect(Config.recallAppears == 7)
        let word = try add("קיר")
        setReview(word, stability: 5, last: at(1, 10), due: at(6, 4))
        let log = try store.answer(word.card(.recognize)!, .good, now: at(6, 10))
        #expect((7..<21).contains(word.card(.recognize)!.state.memory!.stability))
        #expect(word.card(.recall)?.state.due == store.day.start(of: at(6, 10), plusDays: 1))
        _ = try store.undo(log)
        #expect(word.card(.recall) == nil)
    }

    @Test func undoRestoresEverything() throws {
        let word = try add("קיר")
        let card = word.card(.recognize)!
        for rating in [Rating.good, .good, .again] {
            let before = card.state
            let log = try store.answer(card, rating, now: at(1, 12))
            #expect(card.state != before)
            #expect(try store.undo(log)?.id == card.id)
            #expect(card.state == before)
            try store.answer(card, rating, now: at(1, 12))
        }
        #expect(try store.context.fetchCount(FetchDescriptor<ReviewLog>()) == 3)
    }

    @Test func undoReturnsNewWordToLimit() throws {
        _ = try addMany(8)
        let card = try #require(try store.next(now: at(1, 12)))
        let log = try store.answer(card, .good, now: at(1, 12))
        #expect(try store.progress(now: at(1, 13)).newWords == 1)
        _ = try store.undo(log)
        #expect(try store.progress(now: at(1, 13)).newWords == 0)
        #expect(try store.next(now: at(1, 12))?.id == card.id)
    }
}
