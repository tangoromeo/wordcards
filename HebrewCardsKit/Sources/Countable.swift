import Foundation
import SwiftData

/// Предмет для чисел: сколько книг, столов, яиц.
public struct Countable: Equatable, Sendable {
    /// Меньше предметов: задания повторялись бы подряд.
    public static let needed = 3

    public let ru: String
    public let gender: Gender
    public let one: Said
    public let many: Said

    init(ru: String, gender: Gender, one: Said, many: Said) {
        self.ru = ru
        self.gender = gender
        self.one = one
        self.many = many
    }

    /// Число с предметом. «Один» стоит после него, остальные перед ним, «два» меняет форму. От 1 до 99.
    public func counted(_ number: Int) -> Said {
        switch number {
        case 1: one + HebrewNumber.of(gender, 1)
        case 2: (gender == .masculine ? Said("שְׁנֵי", "шнэй") : Said("שְׁתֵּי", "штэй")) + many
        default: HebrewNumber.of(gender, number) + many
        }
    }

    /// «3-я · книга»: nil, если русский род не ясен.
    func ordinalQuestion(_ number: Int) -> String? { RussianOrdinal.ending(ru).map { "\(number)-\($0) · \(ru)" } }

    public var hasOrdinal: Bool { ordinalQuestion(1) != nil }

    /// Который по счёту: הַסֵּפֶר הַשְּׁלִישִׁי. Порядковое после предмета, артикль у обоих.
    public func ordinal(_ number: Int) -> Said {
        let (text, reading) = Hebrew.withArticle(one.hebrew, reading: one.reading)
        return Said(text, reading, voice: Hebrew.spoken(text, reading: reading)) + HebrewNumber.ordinal(gender, number)
    }

    func ordinalNote(_ number: Int) -> String {
        (gender == .masculine ? "Мужской род" : "Женский род")
            + (number <= 10 ? ". Порядковое стоит после предмета, артикль у обоих слов" : ". После десятого берут обычное число, артикль у него тоже есть")
    }

    /// Почему число такое.
    func note(_ number: Int) -> String {
        var out = gender == .masculine ? "Мужской род" : "Женский род"
        let (ending, sound) = gender == .masculine ? ("ות", "от") : ("ים", "им")
        if Hebrew.plain(many.hebrew).hasSuffix(ending) { out += ", хотя множественное кончается на «-\(sound)»" }
        switch number {
        case 1: out += ". «Один» стоит после предмета"
        case 2: out += gender == .masculine ? ". Перед предметом «шнэй», а не «шна́йим»" : ". Перед предметом «штэй», а не «шта́йим»"
        default: break
        }
        return out
    }
}

extension Store {
    /// Предметы из карточек пользователя, которые можно посчитать.
    public func countables() throws -> [Countable] {
        let nouns = try context.fetch(FetchDescriptor<Word>(sortBy: [SortDescriptor(\.createdAt)])).filter { $0.kind == .noun }
        return nouns.compactMap { word in
            guard let item = countable(word) else { return nil }
            // «Адрес» это и כתובת, и מען: какое слово нужно, по вопросу не понять.
            let isAmbiguous = nouns.contains { other in
                other.plain != word.plain && other.ru.contains { $0.caseInsensitiveCompare(item.ru) == .orderedSame }
            }
            return isAmbiguous ? nil : item
        }
    }

    private func countable(_ word: Word) -> Countable? {
        guard word.needsCheck == nil, !Self.uncounted.contains(word.plain), let gender = word.gender, let plural = word.plural,
              let ru = word.ru.first, let one = word.vocalized, let reading = word.translit, !reading.isEmpty,
              let many = plural.vocalized, let manyReading = pluralReading(word, plural), !manyReading.isEmpty,
              // Сочетания вроде יום ראשון и слова, у которых есть только множественное: תחתונים.
              !one.contains(" "), !many.contains(" "), plural.plain != word.plain else { return nil }
        func said(_ text: String, _ reading: String) -> Said { Said(text, reading, voice: Hebrew.spoken(text, reading: reading)) }
        return Countable(ru: ru, gender: gender, one: said(one, reading), many: said(many, manyReading))
    }

    /// Не считают, хотя множественное в справочнике есть. Последняя строка: у них «два» отдельным словом (חודשיים).
    private static let uncounted: Set<String> = [
        "סליחה", "תודה", "שלום", "מוח", "מצב", "צל", "נצח", "קיץ", "חורף", "סתיו", "אביב", "מין", "זכר", "נקבה", "חופש", "אור", "חושך", "חוץ",
        "ענב", "שקט", "שמאל", "ימין", "צפון", "דרום", "מזרח", "מערב", "מים", "חלב", "סוכר", "מלח", "אורז", "קמח", "שמן", "חמאה", "דבש", "בשר", "לחם",
        "כסף", "זהב", "אוויר", "שלג", "גשם", "חול", "אש", "אהבה", "בריאות", "מזל", "עזרה", "זמן", "מוזיקה", "חום", "קור", "רעב", "צמא",
        "יום", "שבוע", "חודש", "שנה", "שעה", "פעם",
    ]
}
