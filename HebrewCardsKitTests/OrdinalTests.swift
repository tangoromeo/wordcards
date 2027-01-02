import Foundation
import Testing
@testable import HebrewCardsKit

private final class OrdinalBundle {}

private func same(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping }

private let lesson = Countable(ru: "урок", gender: .masculine, one: Said("שִׁעוּר", "шиу́р"), many: Said("שִׁעוּרִים", "шиури́м"))
private let book = Countable(ru: "книга", gender: .masculine, one: Said("סֵפֶר", "сэ́фэр"), many: Said("סְפָרִים", "сфари́м"))
private let map = Countable(ru: "карта", gender: .feminine, one: Said("מַפָּה", "мапа́"), many: Said("מַפּוֹת", "мапо́т"))
private let egg = Countable(ru: "яйцо", gender: .feminine, one: Said("בֵּיצָה", "бэца́"), many: Said("בֵּיצִים", "бэци́м"))
private let glasses = Countable(ru: "очки", gender: .masculine, one: Said("סֵפֶר", "сэ́фэр"), many: Said("סְפָרִים", "сфари́м"))

struct ArticleTests {
    @Test(arguments: [
        ("סֵפֶר", "сэ́фэр", "הַסֵּפֶר", "hасэ́фэр"), ("שֻׁלְחָן", "шулха́н", "הַשֻּׁלְחָן", "hашулха́н"), ("בַּיִת", "ба́йит", "הַבַּיִת", "hаба́йит"),
        ("קִיר", "кир", "הַקִּיר", "hаки́р"), ("יֶלֶד", "йэ́лэд", "הַיֶּלֶד", "hайэ́лэд"), ("יְלָדִים", "йэлади́м", "הַיְלָדִים", "hайэлади́м"),
        ("אִישׁ", "иш", "הָאִישׁ", "hаи́ш"), ("רְחוֹב", "рэхо́в", "הָרְחוֹב", "hарэхо́в"), ("עִיר", "ир", "הָעִיר", "hаи́р"), ("עֵץ", "эц", "הָעֵץ", "hаэ́ц"),
        ("עָנָן", "ана́н", "הֶעָנָן", "hэана́н"), ("חָתוּל", "хату́л", "הֶחָתוּל", "hэхату́л"), ("חֻלְצָה", "хулца́", "הַחֻלְצָה", "hахулца́"),
        ("חָכְמָה", "хохма́", "הַחָכְמָה", "hахохма́"), ("הוֹרֶה", "hорэ́", "הַהוֹרֶה", "hаhорэ́"), ("הָרִים", "hари́м", "הֶהָרִים", "hэhари́м"),
        ("אֶרֶץ", "э́рэц", "הָאָרֶץ", "hаа́рэц"), ("הַר", "hар", "הָהָר", "hаhа́р"), ("חַג", "хаг", "הֶחָג", "hэха́г"), ("עַם", "ам", "הָעָם", "hаа́м"),
    ])
    func addsArticle(_ word: String, _ reading: String, _ text: String, _ said: String) {
        let out = Hebrew.withArticle(word, reading: reading)
        #expect(same(out.text, text), "\(out.text)")
        #expect(same(out.reading, said), "\(out.reading)")
    }
}

struct OrdinalTests {
    @Test(arguments: [
        (1, "הַשִּׁעוּר הָרִאשׁוֹן", "hашиу́р hаришо́н"), (2, "הַשִּׁעוּר הַשֵּׁנִי", "hашиу́р hашэни́"), (3, "הַשִּׁעוּר הַשְּׁלִישִׁי", "hашиу́р hашлиши́"),
        (4, "הַשִּׁעוּר הָרְבִיעִי", "hашиу́р hарэвии́"), (5, "הַשִּׁעוּר הַחֲמִישִׁי", "hашиу́р hахамиши́"), (6, "הַשִּׁעוּר הַשִּׁשִּׁי", "hашиу́р hашиши́"),
        (7, "הַשִּׁעוּר הַשְּׁבִיעִי", "hашиу́р hашвии́"), (8, "הַשִּׁעוּר הַשְּׁמִינִי", "hашиу́р hашмини́"), (9, "הַשִּׁעוּר הַתְּשִׁיעִי", "hашиу́р hатшии́"),
        (10, "הַשִּׁעוּר הָעֲשִׂירִי", "hашиу́р hаасири́"), (11, "הַשִּׁעוּר הָאַחַד עָשָׂר", "hашиу́р hааха́д аса́р"),
        (12, "הַשִּׁעוּר הַשְּׁנֵים עָשָׂר", "hашиу́р hашнэйм аса́р"), (20, "הַשִּׁעוּר הָעֶשְׂרִים", "hашиу́р hаэсри́м"),
        (21, "הַשִּׁעוּר הָעֶשְׂרִים וְאֶחָד", "hашиу́р hаэсри́м вээха́д"),
    ])
    func masculine(_ number: Int, _ hebrew: String, _ reading: String) {
        let said = lesson.ordinal(number)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    @Test(arguments: [
        (1, "הַמַּפָּה הָרִאשׁוֹנָה", "hамапа́ hаришона́"), (2, "הַמַּפָּה הַשְּׁנִיָּה", "hамапа́ hашния́"), (3, "הַמַּפָּה הַשְּׁלִישִׁית", "hамапа́ hашлиши́т"),
        (10, "הַמַּפָּה הָעֲשִׂירִית", "hамапа́ hаасири́т"), (11, "הַמַּפָּה הָאַחַת עֶשְׂרֵה", "hамапа́ hааха́т эсрэ́"),
        (12, "הַמַּפָּה הַשְּׁתֵּים עֶשְׂרֵה", "hамапа́ hаштэйм эсрэ́"), (28, "הַמַּפָּה הָעֶשְׂרִים וּשְׁמוֹנֶה", "hамапа́ hаэсри́м ушмо́нэ"),
    ])
    func feminine(_ number: Int, _ hebrew: String, _ reading: String) {
        let said = map.ordinal(number)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    @Test func everyAnswerIsDifferent() {
        for item in [lesson, map] { #expect(Set((1...99).map { Hebrew.plain(item.ordinal($0).hebrew) }).count == 99) }
    }

    /// Слова и чтение идут парами, иначе голос не возьмёт звучание из таблицы. Своё звучание числа сохраняется.
    @Test func voiceKeepsWords() {
        for item in [lesson, book, map, egg] {
            for number in 1...99 {
                let said = item.ordinal(number)
                #expect(said.voice.split(separator: " ").count == said.reading.split(separator: " ").count)
            }
        }
        #expect(map.ordinal(28).voice.hasSuffix("[u.ˈʃmo.ne]"))
        #expect(map.ordinal(12).voice.precomposedStringWithCanonicalMapping.contains("הַשְּׁתֵּיְם".precomposedStringWithCanonicalMapping))
    }

    /// Порядковые свои, но со справочником не расходятся.
    @MainActor @Test func agreesWithDictionary() throws {
        let file = try #require(Bundle(for: OrdinalBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        let dictionary = try #require(WordDictionary(url: file))
        for number in 1...10 {
            let plain = Hebrew.plain(lesson.ordinal(number).hebrew).split(separator: " ")[1].dropFirst()
            let lemma = try #require(dictionary.lemmas(plain: String(plain)).first {
                same(Hebrew.withArticle($0.vocalized ?? "א", reading: $0.reading ?? "а").reading, String(lesson.ordinal(number).reading.split(separator: " ")[1]))
            }, "\(plain)")
            let feminine = try #require(dictionary.forms(lemma.ref).first { $0.tag == "fs" }, "\(plain)")
            let article = Hebrew.withArticle(feminine.vocalized ?? "א", reading: feminine.translit ?? "а")
            let said = map.ordinal(number)
            #expect(same(String(said.hebrew.split(separator: " ")[1]), article.text) && same(String(said.reading.split(separator: " ")[1]), article.reading), "\(plain)")
        }
    }

    @Test(arguments: [
        ("урок", "й"), ("книга", "я"), ("яйцо", "е"), ("море", "е"), ("папа", "й"), ("дверь", "я"), ("словарь", "й"), ("учитель", "й"), ("день", "й"),
        ("возможность", "я"), ("гость", "й"), ("имя", "е"), ("директор (женщина)", "й"), ("комнатное растение", "е"), ("населённый пункт", "й"),
        ("незамужняя", "я"), ("служащий", "й"), ("платье", "е"), ("кофе", "й"), ("апельсин", "й"),
    ])
    func russianEnding(_ word: String, _ ending: String) { #expect(RussianOrdinal.ending(word) == ending) }

    @Test(arguments: ["очки", "часы", "выходные", "интервью", "хрусталь", ""])
    func unclearGenderIsSkipped(_ word: String) { #expect(RussianOrdinal.ending(word) == nil) }

    @Test func explains() {
        #expect(lesson.ordinalNote(3) == "Мужской род. Порядковое стоит после предмета, артикль у обоих слов")
        #expect(map.ordinalNote(11).hasPrefix("Женский род. После десятого"))
    }

    @Test(arguments: ItemLevel.allCases)
    func ordinalTasks(_ level: ItemLevel) {
        var drill = NumberDrill(.ordinals, level: .ten, letters: .singles, items: [book, glasses, map, egg], itemLevel: level)
        let range = switch level {
        case .ten: 1...10
        case .teens: 11...19
        case .tens: 20...99
        }
        var questions: Set<String> = []
        for _ in 0..<2000 {
            let task = drill.next()
            #expect(range.contains(task.number) && task.said == task.item!.ordinal(task.number))
            #expect(task.item != glasses, "Русский род не ясен")
            questions.insert(task.question)
        }
        #expect(questions.contains("\(range.lowerBound)-я · книга") && questions.contains("\(range.lowerBound)-е · яйцо"))
    }

    @Test func mixedTasks() {
        var drill = NumberDrill(.mixed, level: .ten, letters: .singles, items: [book, glasses, map])
        var ordinals = 0
        for _ in 0..<3000 {
            let task = drill.next(), item = task.item!
            if task.question.contains("-") {
                ordinals += 1
                #expect(task.said == item.ordinal(task.number) && item != glasses)
            } else {
                #expect(task.said == item.counted(task.number) && task.question == "\(task.number) · \(item.ru)")
            }
        }
        // Треть предметов только для счёта, у остальных поровну.
        #expect((800...1200).contains(ordinals), "\(ordinals)")
    }

    @Test(arguments: [NumberExercise.ordinals, .mixed], ItemLevel.allCases)
    func neverRunsOut(_ exercise: NumberExercise, _ level: ItemLevel) {
        var drill = NumberDrill(exercise, level: .ten, letters: .singles, items: [book, map, egg], itemLevel: level)
        var last: NumberTask?
        for _ in 0..<500 {
            let task = drill.next()
            #expect(task != last)
            drill.miss(task)
            last = task
        }
    }
}
