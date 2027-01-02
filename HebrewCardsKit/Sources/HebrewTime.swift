/// Время, как его говорят: час в женском роде, минуты без слова «минут» в мужском. После половины считают до следующего часа.
public enum HebrewClock {
    /// Часы от 1 до 12, минуты по пять.
    static func say(_ hour: Int, _ minute: Int) -> Said {
        precondition((1...12).contains(hour) && (0..<60).contains(minute) && minute % 5 == 0)
        let now = HebrewNumber.feminine(hour)
        switch minute {
        case 0: return now
        case 15: return now + Said("וָרֶבַע", "варэ́ва")
        case 30: return now + Said("וָחֵצִי", "вахэ́ци")
        case ..<30: return now + HebrewNumber.and(HebrewNumber.of(.masculine, minute))
        default:
            let next = HebrewNumber.to(HebrewNumber.feminine(hour % 12 + 1))
            return (minute == 45 ? Said("רֶבַע", "рэ́ва") : HebrewNumber.of(.masculine, 60 - minute)) + next
        }
    }

    static func note(_ minute: Int) -> String? {
        switch minute {
        case 0: nil
        case 15, 30: "Час в женском роде"
        case 45: "Четверть до следующего часа. Час в женском роде"
        case ..<30: "Час в женском роде, минуты в мужском"
        default: "\(60 - minute) минут до следующего часа. Час в женском роде, минуты в мужском"
        }
    }

    public static func text(_ number: Int) -> String { "\(number / 100):\(number % 100 < 10 ? "0" : "")\(number % 100)" }
}

/// Время с цифровой клавиатуры: двоеточия на ней нет.
public enum ClockInput {
    /// 730 → 7:30.
    public static func format(_ typed: String) -> String {
        let digits = String(typed.filter { ("0"..."9").contains($0) }.prefix(4))
        return digits.count < 3 ? digits : "\(digits.dropLast(2)):\(digits.suffix(2))"
    }

    /// 7:30 → 730. Одна или две цифры это час: 7 → 700.
    public static func number(_ typed: String) -> Int? {
        let digits = typed.filter { ("0"..."9").contains($0) }
        return Int(digits).map { digits.count < 3 ? $0 * 100 : $0 }
    }
}

/// Даты и дни недели.
enum HebrewDate {
    /// Число в дате мужского рода: חֲמִשָּׁה בְּמֶרְץ.
    static func say(_ day: Int, _ month: Int) -> Said { HebrewNumber.of(.masculine, day) + months[month - 1].said }

    static func question(_ day: Int, _ month: Int) -> String { "\(day) \(months[month - 1].ru)" }

    static func days(in month: Int) -> Int { [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1] }

    static let weekdays: [(ru: String, said: Said)] = [
        ("воскресенье", Said("יוֹם רִאשׁוֹן", "йом ришо́н")), ("понедельник", Said("יוֹם שֵׁנִי", "йом шэни́")), ("вторник", Said("יוֹם שְׁלִישִׁי", "йом шлиши́")),
        ("среда", Said("יוֹם רְבִיעִי", "йом рэвии́")), ("четверг", Said("יוֹם חֲמִישִׁי", "йом хамиши́")), ("пятница", Said("יוֹם שִׁשִּׁי", "йом шиши́")),
        ("суббота", Said("שַׁבָּת", "шаба́т")),
    ]

    private static let months: [(ru: String, said: Said)] = [
        ("января", Said("בְּיָנוּאָר", "бэя́нуар")), ("февраля", Said("בְּפֶבְּרוּאָר", "бэфэ́бруар")), ("марта", Said("בְּמֶרְץ", "бэмэ́рц")),
        ("апреля", Said("בְּאַפְּרִיל", "бэапри́л")), ("мая", Said("בְּמַאי", "бэма́й")), ("июня", Said("בְּיוּנִי", "бэю́ни")),
        ("июля", Said("בְּיוּלִי", "бэю́ли")), ("августа", Said("בְּאוֹגוּסְט", "бэогу́ст")), ("сентября", Said("בְּסֶפְּטֶמְבֶּר", "бэсэптэ́мбэр")),
        ("октября", Said("בְּאוֹקְטוֹבֶּר", "бэокто́бэр")), ("ноября", Said("בְּנוֹבֶמְבֶּר", "бэновэ́мбэр")), ("декабря", Said("בְּדֵצֶמְבֶּר", "бэдэцэ́мбэр")),
    ]
}
