import Foundation
import Testing
@testable import HebrewCardsKit

@MainActor
struct WidgetTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return c
    }()
    let now = Date(timeIntervalSince1970: 1_800_000_000 + 1234)
    let store: Store

    init() throws { store = Store(container: try Store.container(inMemory: true), day: StudyDay(calendar: calendar)) }

    @discardableResult
    func add(_ hebrew: String, status: CardStatus = .active, stability: Double = 5, daysAgo: Double = 3) throws -> Word {
        var draft = WordDraft()
        draft.hebrew = hebrew
        draft.ru = "слово"
        let word = try store.add(draft, now: now)
        var state = CardState()
        state.status = status
        if status != .new {
            state.memory = Memory(stability: stability, difficulty: 5, phase: .review, step: 0)
            state.lastReview = now - daysAgo * 86400
            state.due = now
        }
        word.card(.recognize)!.state = state
        return word
    }

    func words(_ count: Int) -> WidgetWords { WidgetWords(items: (0..<count).map { .init(card: UUID(), text: "\($0)") }) }

    @Test func eightClosestToForgetting() throws {
        let letters = Array("אבגדהוזחטיכל")
        for (i, letter) in letters.enumerated() { try add("\(letter)ר", stability: Double(i + 1)) }
        #expect(Set(try store.widgetWords(now: now).items.map(\.text)) == Set(letters.prefix(8).map { "\($0)ר" }))
    }

    @Test func lessonWordsBeforeDictionary() throws {
        for i in 0..<8 { try add("\(Array("אבגדהוזח")[i])ר", stability: 1).sourceRaw = WordSource.frequency.rawValue }
        for word in ["קיר", "עץ", "בית"] { try add(word, stability: 50) }
        let shown = Set(try store.widgetWords(now: now).items.map(\.text))
        #expect(shown.count == 8)
        #expect(shown.isSuperset(of: ["קיר", "עץ", "בית"]))
    }

    @Test func onlyWordsInWork() throws {
        try add("ידוע", status: .known)
        try add("חדש", status: .new)
        #expect(try store.widgetWords(now: now).items.isEmpty)
    }

    /// На карточке огласовки через 30 дней скрываются, в виджете остаются.
    @Test func nikudAndTranslationAlwaysShown() throws {
        try add("קִיר", stability: 5)
        let old = try add("בַּיִת", stability: Config.nikudHides)
        old.ru = ["дом", "жилище"]
        old.translit = "ба́ит"
        let items = try store.widgetWords(now: now).items
        #expect(Set(items.map(\.text)) == ["קִיר", "בַּיִת"])
        #expect(Set(items.map(\.ru)) == ["слово", "дом"])
        #expect(Set(items.map(\.translit)) == [nil, "ба́ит"])
    }

    /// Файл прежней сборки читается: виджет может проснуться раньше приложения.
    @Test func readsFileWithoutTranslation() throws {
        let old = Data(#"{"items":[{"card":"\#(UUID().uuidString)","text":"קיר"}]}"#.utf8)
        #expect(try JSONDecoder().decode(WidgetWords.self, from: old).items.first?.ru == nil)
    }

    @Test func dayAheadWithNewWordEveryHour() {
        let words = words(5), plan = words.schedule(from: now, calendar: calendar)
        #expect(plan.count == 24)
        #expect(plan[0].date == now)
        #expect(plan.dropFirst().allSatisfy { calendar.component(.minute, from: $0.date) == 0 })
        #expect(zip(plan, plan.dropFirst()).allSatisfy { $0.date < $1.date && $0.item != $1.item })
        #expect(Set(plan.compactMap(\.item?.text)).count == 5)
        // Обновление посреди часа и завтрашнее расписание продолжают тот же ряд.
        #expect(words.schedule(from: now + 60, calendar: calendar)[0].item == plan[0].item)
        #expect(words.schedule(from: plan[7].date, calendar: calendar)[0].item == plan[7].item)
    }

    @Test func emptyPlanHasNoWord() { #expect(words(0).schedule(from: now).allSatisfy { $0.item == nil }) }

    @Test func fileIsRewrittenOnlyWhenChanged() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let words = words(3)
        #expect(WidgetWords.read(folder) == nil)
        #expect(try words.write(folder))
        #expect(try !words.write(folder))
        #expect(WidgetWords.read(folder) == words)
    }

    @Test func tapFindsCard() throws {
        let word = try add("קיר"), item = try #require(try store.widgetWords(now: now).items.first)
        let id = try #require(WidgetWords.card(from: item.url))
        #expect(try store.card(id)?.word?.id == word.id)
        #expect(WidgetWords.card(from: URL(string: "https://card/\(id)")!) == nil)
        try store.delete(word)
        #expect(try store.card(id) == nil)
    }
}
