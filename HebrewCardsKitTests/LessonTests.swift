import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import HebrewCardsKit

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
    return c
}()

private func at(_ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
}

private func item(
    _ hebrew: String, _ user: [String] = [], ru: [String], written: String? = nil, vocalized: String = "", kind: WordKind = .noun,
    correct: Bool = true, doubt: Bool = false, uncertain: Bool = false, opposite: String = "",
    alternatives: [LessonReply.Reading] = [], date: String = "", box: [Double] = [], en: [String] = [],
    also: [String] = []
) -> LessonReply.Item {
    LessonReply.Item(
        hebrew: hebrew, hebrewAsWritten: written ?? hebrew, alsoWritten: also, vocalized: vocalized, translit: "", kind: kind, gender: "none",
        plural: "", userTranslation: user.joined(), userRu: user, userCorrect: correct, ru: ru, en: en, ruPlural: "", opposite: opposite,
        uncertain: uncertain, userDoubt: doubt, alternatives: alternatives, date: date, page: 1, box: box)
}

private func reply(_ items: [LessonReply.Item], sentences: [LessonReply.Sentence] = []) -> LessonReply {
    LessonReply(title: "Дом", items: items, sentences: sentences, phrases: [], notes: [])
}

private func photo(_ width: Int, _ height: Int) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let data = NSMutableData()
    let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(target, context.makeImage()!, nil)
    CGImageDestinationFinalize(target)
    return data as Data
}

@MainActor
struct LessonTests {
    let store: Store
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        let file = try #require(Bundle(for: LessonBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        store = Store(container: try Store.container(inMemory: true), dictionary: try #require(WordDictionary(url: file)),
                      lessonsFolder: folder, day: StudyDay(calendar: calendar))
    }

    @discardableResult
    func learn(_ items: [LessonReply.Item], sentences: [LessonReply.Sentence] = [], day: Int = 1) throws -> Lesson {
        let page = try #require(LessonPage(photo: photo(600, 800)))
        let lesson = try store.createLesson(pages: [page], now: at(day))
        try store.apply(reply(items, sentences: sentences), to: lesson, now: at(day))
        return lesson
    }

    func only(_ item: LessonReply.Item) throws -> Word { try #require(learn([item]).words.first) }

    // MARK: Решение по каждой строке

    @Test func agreedWordIsFilledFromDictionary() throws {
        let word = try only(item("קיר", ["стена"], ru: ["стена"]))
        #expect(word.needsCheck == nil)
        #expect(word.lemmaRef != nil)
        #expect(word.isException == true)
        #expect(word.source == .course)
        #expect(word.verified == .dictionary)
    }

    @Test func missingTranslationComesFromDictionary() throws {
        let word = try only(item("קשה", ru: ["трудный"], kind: .adjective))
        #expect(word.needsCheck == nil)
        #expect(word.ru.first == "трудный")
    }

    @Test(arguments: [("книга", "סֵפֶר"), ("парикмахер", "סַפָּר")])
    func translationChoosesHomonym(ru: String, vocalized: String) throws {
        let word = try only(item("ספר", [ru], ru: [ru]))
        #expect(word.needsCheck == nil)
        #expect(word.vocalized == vocalized)
    }

    @Test func homonymsWithoutTranslationAreAsked() throws {
        let word = try only(item("ספר", ru: ["нечто"]))
        #expect(word.needsCheck?.reason == "Так пишутся разные слова")
        #expect((word.needsCheck?.options.count ?? 0) > 1)
    }

    @Test func sameWordInSeveralEntriesIsNotAsked() throws {
        for item in [item("ישראל", ru: ["Израиль"], written: "יִשְׂרָאֵל", en: ["Israel"]),
                     item("הרבה", ["много"], ru: ["много"], written: "הרבא", kind: .other, en: ["many", "much"]),
                     item("קצת", ["немного"], ru: ["немного"], kind: .other, en: ["a little", "some"])] {
            #expect(try only(item).needsCheck == nil, "\(item.hebrew)")
        }
    }

    @Test func disputes() throws {
        #expect(try only(item("קיר", ["окно"], ru: ["окно"])).needsCheck?.reason == "Перевод расходится со словарём")
        #expect(try only(item("אולי", ["возможный"], ru: ["может быть"], kind: .other, correct: false)).needsCheck?.reason
            == "Перевод на фото неточный")
        #expect(try only(item("שולחן", ["стол"], ru: ["стол"], doubt: true)).needsCheck?.reason == "Ты сомневался")
        #expect(try only(item("קקקקק", ["нечто"], ru: ["нечто"])).needsCheck?.reason == "Нет в словаре")
        #expect(try only(item("בין... ל...", ["между"], ru: ["между"], kind: .pattern)).needsCheck?.reason == "Конструкция с фото")
        let unclear = try only(item("עץ", ["дерево"], ru: ["дерево"], uncertain: true,
                                    alternatives: [.init(hebrew: "עט", ru: "ручка")]))
        #expect(unclear.needsCheck?.options.map(\.ru) == ["дерево", "ручка"])
    }

    @Test func differentNikudIsAsked() throws {
        let word = try only(item("דלת", ["дверь"], ru: ["дверь"], written: "דַלֶת"))
        let check = try #require(word.needsCheck)
        #expect(check.reason == "В словаре другая огласовка")
        #expect(check.options.map(check.origin) == ["Из словаря", "С фото"])
        // Строки, импортированные до пометок.
        var old = check
        for i in old.options.indices { old.options[i].origin = nil }
        #expect(old.options.map(old.origin) == ["Из словаря", "С фото"])
        #expect(Hebrew.conflicts("עַל יָד", "עַל יַד"))
        #expect(!Hebrew.conflicts("על יַד", "עַל יַד"))
        #expect(!Hebrew.conflicts("שֻׁלְחָן", "שׁוּלְחָן"))
    }

    @Test func silentNikudDifferenceComesFromDictionary() throws {
        let word = try only(item("יד", ["рука"], ru: ["рука"], written: "יַד"))
        #expect(word.needsCheck == nil)
        #expect(word.vocalized == "יָד")
    }

    @Test func originIsHonestWithoutRussianInDictionary() throws {
        let check = try #require(only(item("על יד", ["рядом"], ru: ["рядом с"], kind: .other)).needsCheck)
        #expect(check.options.map(check.origin) == ["Перевод с фото", "Перевод от модели"])
    }

    @Test(arguments: [
        ("יָד", "יַד", false), ("דֵלֵת", "דֶּלֶת", false), ("חֲלוֹם", "חַלוֹם", false), ("חָכמה", "חׇכְמָה", false),
        ("שלחן", "שֻׁלְחָן", false), ("מְלך", "מֶלֶךְ", false), ("שולחן", "שֻׁלְחָן", false),
        ("סֵפֶר", "סַפָּר", true), ("דִלת", "דֶּלֶת", true), ("טוּב", "טוֹב", true), ("שָׂם", "שָׁם", true), ("כֹל", "כֻּל", true),
    ])
    func onlySoundMatters(a: String, b: String, different: Bool) {
        #expect(Hebrew.soundsDifferent(a, b) == different)
        #expect(Hebrew.soundsDifferent(b, a) == different)
    }

    @Test func pluralFindsBaseForm() throws {
        let women = try only(item("נשים", ["женщины"], ru: ["женщина"]))
        #expect(women.needsCheck == nil)
        #expect(women.plain == "אישה")
        #expect(women.ru.first == "женщина")
        let long = try only(item("ארוכות", ["длинные"], ru: ["длинный"], kind: .adjective))
        #expect(long.plain == "ארוך")
        #expect(long.ru.first == "длинный")
    }

    @Test func adjectiveFormsShareCardAndStayVisible() throws {
        let together = try only(item("גרוש", ["разведённый"], ru: ["разведённый"], kind: .adjective, also: ["גְרוּשָׁה"]))
        #expect(together.writtenForms == ["גְרוּשָׁה"])
        // Модель всё же дала форму отдельной строкой.
        let lesson = try learn([item("נשוי", ["женатый"], ru: ["женатый"], kind: .adjective),
                                item("נשואה", ["замужняя"], ru: ["женатый"], kind: .adjective)])
        #expect(lesson.words.count == 1)
        #expect(lesson.words.first?.writtenForms == ["נשואה"])
    }

    @Test func feminineNounIsItsOwnWord() throws {
        let lesson = try learn([item("רווק", ["холостяк"], ru: ["холостяк"], en: ["bachelor"]),
                                item("רווקה", ["незамужняя"], ru: ["незамужняя"], en: ["bachelorette"])])
        #expect(Set(lesson.words.map(\.plain)) == ["רווק", "רווקה"])
        #expect(lesson.words.allSatisfy { $0.writtenForms == nil })
    }

    @Test func feminineNounIsNotTakenForVerb() throws {
        try learn([
            item("סופרת", ru: ["писательница"], vocalized: "סוֹפֶרֶת", en: ["writer"]),
            item("תיירת", ru: ["туристка"], vocalized: "תַּיֶּרֶת", en: ["female tourist"]),
            item("מנהלת", ru: ["директор (женщина)", "управляющая"], vocalized: "מְנַהֶלֶת", en: ["manager"]),
        ])
        let words = try store.words().sorted { $0.createdAt < $1.createdAt }
        #expect(words.map(\.plain) == ["סופרת", "תיירת", "מנהלת"])
        #expect(words.map(\.vocalized) == ["סוֹפֶרֶת", "תַּיֶּרֶת", "מְנַהֶלֶת"])
        #expect(words.map(\.kind) == [.noun, .noun, .noun])
        #expect(words[0].translit == "софэ́рэт")
        // Повтор на другом уроке не заводит вторую карточку.
        try learn([item("תיירת", ru: ["туристка"], vocalized: "תַּיֶּרֶת", en: ["female tourist"])], day: 2)
        #expect(try store.words().count == 3)
    }

    @Test func nameIsNotTakenForPronoun() throws {
        try learn([
            item("שלו", ru: ["его"], vocalized: "שֶׁלּוֹ", kind: .other), item("שלה", ru: ["её"], vocalized: "שֶׁלָּהּ", kind: .other),
        ])
        let words = try store.words().sorted { $0.createdAt < $1.createdAt }
        #expect(words.map(\.vocalized) == ["שֶׁלּוֹ", "שֶׁלָּהּ"])
        #expect(words.allSatisfy { $0.needsCheck == nil })
    }

    /// Ни перевод, ни огласовки не сошлись: показать прочитанное целиком, а не чужое слово из словаря.
    @Test func otherWordWithSameLettersIsNotOffered() throws {
        try learn([item("שלו", ru: ["безмятежность"], vocalized: "שֶׁלּוּ", kind: .noun)])
        let check = try #require(try store.words().first?.needsCheck)
        #expect(check.reason == "Нет в словаре")
        #expect(check.options.map(\.hebrew) == ["שֶׁלּוּ"])
    }

    @Test func wrongCardReturnsToCheck() throws {
        let lesson = try learn([item("עיתונאית", ru: ["журналистка"], vocalized: "עִתּוֹנָאִית", en: ["journalist"]), item("ספר", ["книга"], ru: ["книга"])])
        // Так карточку заводила прежняя сверка.
        let word = try #require(lesson.words.first { $0.plain == "עיתונאית" }), dictionary = try #require(store.dictionary)
        let wrong = try #require(dictionary.lemmas(plain: "עיתונאי").first { $0.kind == .adjective })
        var draft = WordDraft(lemma: wrong, dictionary: dictionary)
        draft.ru = "журналистка"
        func spoil() throws {
            try store.resolve(word, with: draft)
            word.writtenForms = ["עיתונאית"]
        }
        try spoil()
        let state = try #require(word.card(.recognize)).state
        #expect(try store.recheck().map(\.id) == [word.id])
        let check = try #require(word.needsCheck)
        #expect(check.options.map(\.hebrew) == ["עִתּוֹנָאִית", "עִתּוֹנָאִי"])
        #expect(word.card(.recognize)?.state == state)
        #expect(try store.recheck().isEmpty)
        try store.resolve(word, with: check.options[0])
        #expect(word.plain == "עיתונאית" && word.translit == "итонаи́т" && word.kind == .noun)
        #expect(try store.recheck().isEmpty)
        // Оставленное пользователем больше не спрашивается.
        try spoil()
        try store.recheck()
        try store.resolve(word, with: try #require(word.needsCheck?.options.last))
        word.writtenForms = ["עיתונאית"]
        #expect(try store.recheck().isEmpty)
    }

    /// Уроки, сохранённые до появления поля, должны открываться.
    @Test func oldReplyIsReadable() throws {
        let data = try JSONEncoder().encode(reply([item("קיר", ru: ["стена"])]))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var items = try #require(json["items"] as? [[String: Any]])
        items[0]["alsoWritten"] = nil
        json["items"] = items
        #expect(try JSONDecoder().decode(LessonReply.self, from: JSONSerialization.data(withJSONObject: json)).items.count == 1)
    }

    @Test func pluralWithOwnMeaningStays() throws {
        #expect(try only(item("שירותים", ["туалет"], ru: ["туалет"])).plain == "שירותים")
        #expect(try only(item("אלוהים", ["бог"], ru: ["бог"])).plain == "אלוהים")
    }

    @Test func meaningsIgnoreEndings() {
        #expect(Meaning.overlap(["длинная"], ["длинный"]))
        #expect(Meaning.overlap(["фото, картина"], ["картина; изображение"]))
        #expect(!Meaning.overlap(["стол"], ["столица"]))
        #expect(!Meaning.overlap(["банк"], ["банка"]))
    }

    // MARK: Повторы, примеры, пары

    @Test func knownWordGetsExampleAndIsNotRepeated() throws {
        var draft = WordDraft()
        draft.hebrew = "קיר"
        draft.ru = "стена"
        let old = try store.add(draft, now: at(1))
        let sentence = LessonReply.Sentence(hebrew: "הקיר לבן", corrected: "", ru: "Стена белая", words: ["קיר"])
        let lesson = try learn([item("קיר", ["стена"], ru: ["стена"], box: [50, 100, 400, 160])], sentences: [sentence], day: 2)
        #expect(try store.words().count == 1)
        #expect(old.examples == ["הקיר לבן\nСтена белая"])
        #expect(old.crop != nil)
        // Неудачный урок не оставляет следов, а старое слово остаётся.
        try store.remove(lesson)
        #expect(try store.words().count == 1)
        #expect(old.examples.isEmpty)
        #expect(old.crop == nil)
    }

    @Test func oppositesPointToEachOther() throws {
        let lesson = try learn([
            item("חדש", ru: ["новый"], kind: .adjective, opposite: "ישן"), item("ישן", ru: ["старый"], kind: .adjective, opposite: "חדש"),
        ])
        #expect(lesson.words.count == 2)
        #expect(lesson.words.allSatisfy { $0.antonym != nil })
    }

    @Test func oppositeIsNotTakenFromOtherWord() throws {
        let lesson = try learn([
            item("צפונה", ru: ["на север"], vocalized: "צָפוֹנָה", kind: .other, opposite: "דרומה"),
            item("דרומה", ru: ["на юг"], vocalized: "דָּרוֹמָה", kind: .other, opposite: "צפונה"),
        ])
        let south = try #require(lesson.words.first { $0.plain == "דרומה" })
        #expect(south.antonym == "צָפוֹנָה")
        // Так её записала прежняя сборка.
        south.antonym = "צָפוּן"
        try store.repairAntonyms()
        #expect(south.antonym == "צָפוֹנָה")
        // Огласовки со своей карточки остаются, даже если модель написала иначе.
        south.antonym = "צָפֹנָה"
        try store.repairAntonyms()
        #expect(south.antonym == "צָפֹנָה")
    }

    @Test(arguments: [
        ("מָחֳרָתַיִם", "мохората́йим", "מוֹחוֹרָתַיִם"), ("צׇהֳרַיִם", "цоhора́йим", "צוֹהוֹרַיִם"), ("חָכְמָה", "хохма́", "חוֹכְמָה"),
        ("מָאֳרָק", "маора́к", "מָאוֹרָק"), ("כָּל כָּךְ", "кол ках", "כּוֹל כָּךְ"), ("שָׁלוֹם", "шало́м", "שָׁלוֹם"),
        ("חֳדָשִׁים גְּדוֹלִים", "ходаши́м гдоли́м", "חוֹדָשִׁים גְּדוֹלִים"), ("מְנוּחָה", "мэнуха́", "מְנוּחָה"),
    ])
    func voiceGetsPlainO(_ text: String, _ reading: String, _ spoken: String) {
        #expect(Hebrew.spoken(text, reading: reading) == spoken.precomposedStringWithCanonicalMapping)
        #expect(Hebrew.spoken("מָחֳרָתַיִם", reading: nil) == "מָחוֹרָתַיִם".precomposedStringWithCanonicalMapping)
    }

    @Test func removeDeletesAddedWords() throws {
        let lesson = try learn([item("קיר", ["стена"], ru: ["стена"]), item("קקקקק", ["нечто"], ru: ["нечто"])])
        try store.remove(lesson)
        #expect(try store.words().isEmpty)
        #expect(try store.lessons().isEmpty)
    }

    // MARK: Проверка при первом показе

    @Test func chosenWordStartsLearning() throws {
        let lesson = try learn([item("קיר", ["окно"], ru: ["окно"])])
        let card = try #require(try store.next(now: at(1)))
        let word = try #require(card.word), check = try #require(word.needsCheck)
        #expect(word.lemmaRef == nil)
        #expect(store.photo(lesson, page: 1) != nil)
        let option = try #require(check.options.last)
        try store.resolve(word, with: option)
        #expect(word.needsCheck == nil)
        #expect(word.lemmaRef != nil)
        #expect(word.ru.first == "стена")
        // Проверять больше нечего, снимок не нужен.
        #expect(store.photo(lesson, page: 1) == nil)
        #expect(try store.next(now: at(1))?.id == card.id)
    }

    @Test func choosingKnownWordMergesIt() throws {
        let first = try only(item("קיר", ["стена"], ru: ["стена"]))
        let word = try only(item("קקקקק", ["нечто"], ru: ["нечто"]))
        var option = WordDraft(word: first)
        option.lemmaRef = first.lemmaRef
        try store.resolve(word, with: option)
        #expect(try store.words().map(\.id) == [first.id])
    }

    @Test func notMoreThanTwoChecksInRow() throws {
        try learn([
            item("קקקק", ["а"], ru: ["первое"]), item("גגגג", ["б"], ru: ["второе"]), item("דדדד", ["в"], ru: ["третье"]),
            item("קיר", ["стена"], ru: ["стена"]),
        ])
        for word in try store.words() where word.needsCheck == nil { word.rank = nil }
        #expect(try store.next(now: at(1), checksInRow: 0)?.word?.needsCheck != nil)
        #expect(try store.next(now: at(1), checksInRow: 1)?.word?.needsCheck != nil)
        #expect(try store.next(now: at(1), checksInRow: 2)?.word?.needsCheck == nil)
    }

    @Test func lastLessonFirstAndDatesFromPage() throws {
        try learn([item("קיר", ["стена"], ru: ["стена"])], day: 3)
        try learn([item("עץ", ["дерево"], ru: ["дерево"], date: "2026-05-01")], day: 4)
        #expect(try store.next(now: at(4))?.word?.plain == "קיר")
    }

    // MARK: Запрос, ответ, снимок

    @Test func requestAndReply() throws {
        let page = try #require(LessonPage(photo: photo(3000, 4000)))
        #expect(max(page.width, page.height) <= 2000)
        #expect(LessonPage.longSide(4000, 4000) < 2000)
        let body = try LessonRequest.body(model: .opus, pages: [page], text: nil)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["model"] as? String == "anthropic/claude-opus-5.6")
        #expect((json["provider"] as? [String: Any])?["only"] as? [String] == ["anthropic"])
        let request = LessonRequest.upload(key: "k")
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/messages")
        #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer k")

        func message(_ text: String, stop: String = "end_turn") throws -> Data {
            try JSONSerialization.data(withJSONObject: ["stop_reason": stop, "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]]])
        }
        let good = String(decoding: try JSONEncoder().encode(reply([item("קיר", ru: ["стена"])])), as: UTF8.self)
        #expect(try LessonRequest.parse(message(good), status: 200).items.count == 1)
        #expect(throws: LessonFailure.unreadable) { try LessonRequest.parse(message(good, stop: "max_tokens"), status: 200) }
        #expect(throws: LessonFailure.unreadable) { try LessonRequest.parse(message("{}"), status: 200) }
        let empty = String(decoding: try JSONEncoder().encode(reply([])), as: UTF8.self)
        #expect(throws: LessonFailure.empty) { try LessonRequest.parse(message(empty), status: 200) }
        #expect(throws: LessonFailure.badKey) { try LessonRequest.parse(Data(), status: 401) }
        #expect(throws: LessonFailure.busy) { try LessonRequest.parse(Data(), status: 529) }
        #expect(throws: LessonFailure.noMoney) { try LessonRequest.parse(Data(), status: 402) }
        // Ошибка с кодом 200, в обоих видах, которые отдаёт OpenRouter.
        let poor = Data(#"{"error":{"code":402,"message":"Insufficient credits"}}"#.utf8)
        #expect(throws: LessonFailure.noMoney) { try LessonRequest.parse(poor, status: 200) }
        let busy = Data(#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#.utf8)
        #expect(throws: LessonFailure.busy) { try LessonRequest.parse(busy, status: 200) }
    }

    /// Ключи схемы и структуры совпадают, иначе ни один ответ не разберётся.
    @Test func schemaMatchesReply() throws {
        let data = try JSONEncoder().encode(reply([item("קיר", ru: ["стена"])]))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let properties = try #require(LessonReply.schema["properties"] as? [String: Any])
        #expect(Set(json.keys) == Set(properties.keys))
        let items = try #require(((properties["items"] as? [String: Any])?["items"] as? [String: Any])?["properties"] as? [String: Any])
        #expect(Set(try #require((json["items"] as? [[String: Any]])?.first).keys) == Set(items.keys))
    }

    @Test func cropRejectsBadBoxes() {
        let jpeg = photo(600, 800)
        #expect(LessonPage.crop(jpeg, box: [50, 100, 400, 160]) != nil)
        #expect(LessonPage.crop(jpeg, box: []) == nil)
        #expect(LessonPage.crop(jpeg, box: [0.1, 0.2, 0.8, 0.3]) == nil)
        #expect(LessonPage.crop(jpeg, box: [400, 160, 50, 100]) == nil)
        #expect(LessonPage.crop(jpeg, box: [50, 100, 900, 160]) == nil)
    }
}

private final class LessonBundle {}
