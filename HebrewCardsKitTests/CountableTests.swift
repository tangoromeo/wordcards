import Foundation
import Testing
@testable import HebrewCardsKit

private final class CountableBundle {}

private func same(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping }

private let book = Countable(ru: "книга", gender: .masculine, one: Said("סֵפֶר", "сэ́фэр"), many: Said("סְפָרִים", "сфари́м"))
private let table = Countable(ru: "стол", gender: .masculine, one: Said("שֻׁלְחָן", "шулха́н"), many: Said("שֻׁלְחָנוֹת", "шулхано́т"))
private let map = Countable(ru: "карта", gender: .feminine, one: Said("מַפָּה", "мапа́"), many: Said("מַפּוֹת", "мапо́т"))
private let egg = Countable(ru: "яйцо", gender: .feminine, one: Said("בֵּיצָה", "бэца́"), many: Said("בֵּיצִים", "бэци́м"))

struct CountedTests {
    @Test(arguments: [
        (1, "סֵפֶר אֶחָד", "сэ́фэр эха́д"), (2, "שְׁנֵי סְפָרִים", "шнэй сфари́м"), (3, "שְׁלוֹשָׁה סְפָרִים", "шлоша́ сфари́м"),
        (4, "אַרְבָּעָה סְפָרִים", "арбаа́ сфари́м"), (5, "חֲמִשָּׁה סְפָרִים", "хамиша́ сфари́м"), (6, "שִׁשָּׁה סְפָרִים", "шиша́ сфари́м"),
        (7, "שִׁבְעָה סְפָרִים", "шива́ сфари́м"), (8, "שְׁמוֹנָה סְפָרִים", "шмона́ сфари́м"), (9, "תִּשְׁעָה סְפָרִים", "тиша́ сфари́м"),
        (10, "עֲשָׂרָה סְפָרִים", "асара́ сфари́м"), (11, "אַחַד עָשָׂר סְפָרִים", "аха́д аса́р сфари́м"), (12, "שְׁנֵים עָשָׂר סְפָרִים", "шнэйм аса́р сфари́м"),
        (13, "שְׁלוֹשָׁה עָשָׂר סְפָרִים", "шлоша́ аса́р сфари́м"), (19, "תִּשְׁעָה עָשָׂר סְפָרִים", "тиша́ аса́р сфари́м"), (20, "עֶשְׂרִים סְפָרִים", "эсри́м сфари́м"),
        (21, "עֶשְׂרִים וְאֶחָד סְפָרִים", "эсри́м вээха́д сфари́м"), (22, "עֶשְׂרִים וּשְׁנַיִם סְפָרִים", "эсри́м ушна́йим сфари́м"),
        (35, "שְׁלוֹשִׁים וַחֲמִשָּׁה סְפָרִים", "шлоши́м вахамиша́ сфари́м"), (49, "אַרְבָּעִים וְתִשְׁעָה סְפָרִים", "арбаи́м вэтиша́ сфари́м"),
    ])
    func countsBooks(_ number: Int, _ hebrew: String, _ reading: String) {
        let said = book.counted(number)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    @Test(arguments: [
        (1, "מַפָּה אַחַת", "мапа́ аха́т"), (2, "שְׁתֵּי מַפּוֹת", "штэй мапо́т"), (3, "שָׁלוֹשׁ מַפּוֹת", "шало́ш мапо́т"), (10, "עֶשֶׂר מַפּוֹת", "э́сэр мапо́т"),
        (11, "אַחַת עֶשְׂרֵה מַפּוֹת", "аха́т эсрэ́ мапо́т"), (12, "שְׁתֵּים עֶשְׂרֵה מַפּוֹת", "штэйм эсрэ́ мапо́т"), (21, "עֶשְׂרִים וְאַחַת מַפּוֹת", "эсри́м вэаха́т мапо́т"),
        (22, "עֶשְׂרִים וּשְׁתַּיִם מַפּוֹת", "эсри́м ушта́йим мапо́т"),
    ])
    func countsMaps(_ number: Int, _ hebrew: String, _ reading: String) {
        let said = map.counted(number)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    /// Род берётся у предмета, а не у окончания множественного.
    @Test func endingDoesNotDecide() {
        #expect(same(table.counted(3).hebrew, "שְׁלוֹשָׁה שֻׁלְחָנוֹת"))
        #expect(same(egg.counted(3).hebrew, "שָׁלוֹשׁ בֵּיצִים"))
    }

    /// Роды различаются у всех чисел, кроме круглых десятков, и все ответы разные.
    @Test func gendersDiffer() {
        for number in 1...99 {
            let isRound = number >= 20 && number % 10 == 0
            #expect((HebrewNumber.of(.masculine, number) == HebrewNumber.of(.feminine, number)) == isRound, "\(number)")
        }
        for item in [book, map] {
            #expect(Set((1...99).map { Hebrew.plain(item.counted($0).hebrew) }).count == 99)
            #expect(Set((1...99).map { item.counted($0).reading }).count == 99)
        }
    }

    @Test func onlyOneStandsAfter() {
        for item in [book, map] {
            for number in 1...99 {
                let said = item.counted(number)
                #expect(number == 1 ? said.hebrew.hasPrefix(item.one.hebrew) : said.hebrew.hasSuffix(item.many.hebrew))
            }
        }
    }

    @Test func explains() {
        #expect(book.note(3) == "Мужской род")
        #expect(map.note(15) == "Женский род")
        #expect(table.note(3) == "Мужской род, хотя множественное кончается на «-от»")
        #expect(egg.note(3) == "Женский род, хотя множественное кончается на «-им»")
        #expect(book.note(1).hasSuffix("«Один» стоит после предмета"))
        #expect(book.note(2).contains("шнэй") && map.note(2).contains("штэй"))
    }

    @Test(arguments: ItemLevel.allCases)
    func numbersFitLevel(_ level: ItemLevel) {
        var drill = NumberDrill(.items, level: .ten, letters: .singles, items: [book, table, map, egg], itemLevel: level)
        let range = switch level {
        case .ten: 1...10
        case .teens: 11...19
        case .tens: 20...99
        }
        var counts: [Int: Int] = [:], things: Set<String> = []
        for _ in 0..<3000 {
            let task = drill.next()
            #expect(range.contains(task.number))
            #expect(task.question == "\(task.number) · \(task.item!.ru)" && task.said == task.item!.counted(task.number))
            counts[task.number, default: 0] += 1
            things.insert(task.item!.ru)
        }
        #expect(things.count == 4)
        #expect(counts.count == range.count)
        if level == .ten { #expect(counts[1]! > counts[5]! && counts[2]! > counts[5]!) }
    }

    /// Самый бедный случай: три предмета и одни ошибки. Задания не должны кончиться.
    @Test(arguments: ItemLevel.allCases)
    func neverRunsOut(_ level: ItemLevel) {
        var drill = NumberDrill(.items, level: .ten, letters: .singles, items: [book, table, map], itemLevel: level)
        var last: NumberTask?
        for _ in 0..<500 {
            let task = drill.next()
            #expect(task != last)
            drill.miss(task)
            last = task
        }
    }
}

@MainActor
struct CountableTests {
    let store: Store

    init() throws {
        let file = try #require(Bundle(for: CountableBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        store = Store(container: try Store.container(inMemory: true), dictionary: try #require(WordDictionary(url: file)))
    }

    @discardableResult
    private func add(_ plain: String, _ vocalized: String?, _ translit: String?, _ ru: [String], _ gender: Gender? = .masculine,
                     many: (String, String?, String?)?, kind: WordKind = .noun) throws -> Word {
        let word = Word(kind: kind, plain: plain, vocalized: vocalized, ru: ru, source: .course, date: .now)
        word.translit = translit
        word.genderRaw = gender?.rawValue
        if let many { word.forms = [WordForm(tag: "plural", plain: many.0, vocalized: many.1, translit: many.2)] }
        store.context.insert(word)
        try store.save()
        return word
    }

    @discardableResult
    private func addBook() throws -> Word { try add("ספר", "סֵפֶר", "сэ́фэр", ["книга"], many: ("ספרים", "סְפָרִים", "сфари́м")) }

    private func names() throws -> [String] { try store.countables().map(\.ru) }

    @Test func takesCard() throws {
        try addBook()
        #expect(try store.countables() == [book])
    }

    @Test func skipsIncomplete() throws {
        let many = ("ספרים", "סְפָרִים", "сфари́м") as (String, String?, String?)
        try add("א", nil, "а", ["без огласовки"], many: many)
        try add("ב", "בּ", nil, ["без чтения"], many: many)
        try add("ג", "גּ", "г", ["без рода"], nil, many: many)
        try add("ד", "דּ", "д", ["без множественного"], many: nil)
        try add("ה", "ה", "h", ["множественное без огласовки"], many: ("המ", nil, "hим"))
        try add("ו", "ו", "в", ["множественное без чтения"], many: ("ומ", "וִם", nil))
        try add("ז", "ז", "з", [], many: many)
        try add("ח", "ח", "х", ["не существительное"], many: many, kind: .adjective)
        #expect(try names() == [])
    }

    @Test func skipsUnchecked() throws {
        let word = try addBook()
        word.needsCheck = NeedsCheck(reason: "Проверьте", options: [])
        try store.save()
        #expect(try names() == [])
    }

    @Test func skipsUncounted() throws {
        try add("תודה", "תּוֹדָה", "тода́", ["спасибо"], .feminine, many: ("תודות", "תּוֹדוֹת", "тодо́т"))
        try add("חודש", "חֹדֶשׁ", "хо́дэш", ["месяц"], many: ("חודשים", "חֳדָשִׁים", "ходаши́м"))
        try add("יום ראשון", "יוֹם רִאשׁוֹן", "йом ришо́н", ["воскресенье"], many: ("ימי ראשון", "יְמֵי רִאשׁוֹן", "йемэ́й ришо́н"))
        try add("תחתונים", "תַּחְתּוֹנִים", "тахтони́м", ["трусы"], many: ("תחתונים", "תַּחְתּוֹנִים", "тахтони́м"))
        #expect(try names() == [])
    }

    @Test func skipsSameTranslation() throws {
        try addBook()
        try add("כתובת", "כְּתֹבֶת", "кто́вэт", ["адрес"], .feminine, many: ("כתובות", "כְּתוֹבוֹת", "ктово́т"))
        try add("מען", "מַעַן", "ма́ан", ["Адрес"], many: ("מענים", "מְעָנִים", "мэани́м"))
        // У «папы» перевод «отец» второй, у «отца» единственный: вопрос «отец» неясен, вопрос «папа» ясен.
        try add("אבא", "אַבָּא", "а́ба", ["папа", "отец"], many: ("אבות", "אָבוֹת", "аво́т"))
        try add("אב", "אָב", "ав", ["отец"], many: ("אבות", "אָבוֹת", "аво́т"))
        #expect(try names() == ["книга", "папа"])
    }

    /// Чтения множественного в карточке может не быть, тогда оно из справочника.
    @Test func findsReadingInDictionary() throws {
        var draft = WordDraft()
        draft.hebrew = "קיר"
        draft.ru = "стена"
        let wall = try store.add(draft, now: .now)
        for i in wall.forms.indices { wall.forms[i].translit = nil }
        try store.save()
        let item = try #require(try store.countables().first)
        #expect(same(item.counted(3).reading, "шлоша́ киро́т"))
        #expect(item.note(3).contains("«-от»"))
    }

    /// Голос читает ָ как «а», поэтому «о» ему пишется отдельно, а на экране запись прежняя.
    @Test func voiceHearsO() throws {
        try add("צהריים", "צׇהֳרַיִם", "цоhора́йим", ["полдень"], many: ("צהרימ", "צׇהֳרִים", "цоhори́м"))
        let said = try #require(try store.countables().first).counted(3)
        #expect(said.voice.contains("וֹה") && !said.hebrew.contains("צוֹ"))
    }
}
