import Foundation

/// Что сказать и как это прочесть.
public struct Said: Equatable, Sendable {
    public let hebrew: String
    public let reading: String
    /// Запись для голоса. Отличается там, где обычную он читает иначе: שְׁתֵּים у него «штэм».
    /// Где он ошибается в ударении, за словом в скобках звучание: שְׁמוֹנֶה[ˈʃmo.ne]. Читает её `spoken`.
    public let voice: String

    init(_ hebrew: String, _ reading: String, voice: String? = nil, sound: String? = nil) {
        self.hebrew = hebrew
        self.reading = reading
        self.voice = (voice ?? hebrew) + (sound.map { "[\($0)]" } ?? "")
    }

    /// Запись для голоса по кускам: текст и звучание, если оно задано.
    public static func spoken(_ voice: String) -> [(text: String, sound: String?)] {
        var out: [(text: String, sound: String?)] = []
        for (i, word) in voice.split(separator: " ").enumerated() {
            if i > 0 { out.append((" ", nil)) }
            guard let open = word.firstIndex(of: "["), let close = word.firstIndex(of: "]") else { out.append((String(word), nil)); continue }
            out.append((String(word[..<open]), String(word[word.index(after: open)..<close])))
            let rest = word[word.index(after: close)...]
            if !rest.isEmpty { out.append((String(rest), nil)) }
        }
        return out
    }

    private static let prefixSounds = ["у": "u", "ва": "va", "вэ": "ve", "ли": "li", "лэ": "le", "hа": "ha", "hэ": "he"]

    /// То же слово с приставкой.
    func prefixed(_ prefix: String, _ reading: String, soft: (String) -> String) -> Said {
        // Приставка относится к первому слову, звучание может быть и у следующих.
        var words = (prefix + soft(voice)).components(separatedBy: " ")
        words[0] = words[0].replacingOccurrences(of: "[", with: "[\(Self.prefixSounds[reading]!).")
        return Said(prefix + soft(hebrew), reading + self.reading, voice: words.joined(separator: " "))
    }

    static func + (a: Said, b: Said) -> Said { Said("\(a.hebrew) \(b.hebrew)", "\(a.reading) \(b.reading)", voice: "\(a.voice) \(b.voice)") }
}

/// Числа словами. Таблица своя: в справочнике у части чисел нет ударения, а части нет совсем.
public enum HebrewNumber {
    /// Женский род: так считают, решают примеры и называют номера. От 0 до 9999.
    public static func feminine(_ number: Int) -> Said { of(.feminine, number) }

    /// Мужской род нужен только перед предметами, от 1 до 99.
    static func of(_ gender: Gender, _ number: Int) -> Said {
        let (units, teens) = gender == .masculine ? (Self.masculineUnits, Self.masculineTeens) : (Self.units, Self.teens)
        precondition((0...9999).contains(number))
        if number == 0 { return Said("אֶפֶס", "э́фэс") }
        var parts: [Said] = []
        if number >= 1000 { parts.append(thousands[number / 1000 - 1]) }
        if number % 1000 >= 100 { parts.append(hundreds[number % 1000 / 100 - 1]) }
        let rest = number % 100
        switch rest {
        case 0: break
        case 1...10: parts.append(units[rest - 1])
        case 11...19: parts.append(teens[rest - 11])
        default:
            parts.append(tens[rest / 10 - 2])
            if rest % 10 > 0 { parts.append(units[rest % 10 - 1]) }
        }
        // «И» стоит один раз, перед последней частью: מֵאָה עֶשְׂרִים וְחָמֵשׁ.
        if parts.count > 1 { parts.append(and(parts.removeLast())) }
        return parts.dropFirst().reduce(parts[0], +)
    }

    /// ו перед словом: וּ перед шва и губными, וַ перед ֲ, иначе וְ.
    static func and(_ said: Said) -> Said {
        let (letter, marks) = first(said.hebrew)
        if marks.contains(0x05B2) { return said.prefixed("וַ", "ва", soft: soft) }
        if marks.contains(0x05B0) || "במפ".contains(letter) { return said.prefixed("וּ", "у", soft: soft) }
        return said.prefixed("וְ", "вэ", soft: soft)
    }

    /// ל перед словом: לִ перед шва, иначе לְ.
    static func to(_ said: Said) -> Said {
        first(said.hebrew).marks.contains(0x05B0)
            ? said.prefixed("לִ", "ли", soft: soft) : said.prefixed("לְ", "лэ", soft: soft)
    }

    /// Какой по счёту, с артиклем, от 1 до 99. После десятого порядковых нет, берут обычное число: הָאַחַד עָשָׂר.
    static func ordinal(_ gender: Gender, _ number: Int) -> Said {
        precondition((1...99).contains(number))
        let said = number <= 10 ? (gender == .masculine ? masculineOrdinals : ordinals)[number - 1] : of(gender, number)
        let word = said.hebrew.components(separatedBy: " ")[0], sound = said.reading.components(separatedBy: " ")[0]
        // Точка после артикля нужна и в записи для голоса, поэтому первое слово в ней заменяется целиком.
        let (text, reading) = Hebrew.withArticle(word, reading: sound)
        let rest = said.hebrew.dropFirst(word.count), voice = said.voice.components(separatedBy: " ")
        let first = voice[0] == word ? text : Hebrew.withArticle(voice[0], reading: sound).text
        return Said(text + rest, reading + said.reading.dropFirst(sound.count), voice: ([first] + voice.dropFirst()).joined(separator: " "))
    }

    private static func first(_ text: String) -> (letter: Character, marks: Set<UInt32>) {
        let scalars = text.decomposedStringWithCanonicalMapping.unicodeScalars
        let marks = scalars.dropFirst().prefix { !(0x05D0...0x05EA).contains($0.value) }
        return (Character(scalars.first!), Set(marks.map(\.value)))
    }

    /// После приставки в начальном תּ точки нет: תֵּשַׁע, но וְתֵשַׁע.
    private static func soft(_ text: String) -> String {
        guard first(text).letter == "ת" else { return text }
        var scalars = Array(text.decomposedStringWithCanonicalMapping.unicodeScalars)
        let end = scalars.dropFirst().firstIndex { (0x05D0...0x05EA).contains($0.value) } ?? scalars.count
        if let dagesh = scalars[..<end].firstIndex(where: { $0.value == 0x05BC }) { scalars.remove(at: dagesh) }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out).precomposedStringWithCanonicalMapping
    }

    private static let units = [
        Said("אַחַת", "аха́т"), Said("שְׁתַּיִם", "шта́йим"), Said("שָׁלוֹשׁ", "шало́ш"), Said("אַרְבַּע", "арба́"), Said("חָמֵשׁ", "хамэ́ш"),
        Said("שֵׁשׁ", "шэш"), Said("שֶׁבַע", "шэ́ва"), Said("שְׁמוֹנֶה", "шмо́нэ", sound: "ˈʃmo.ne"), Said("תֵּשַׁע", "тэ́ша", sound: "ˈte.ʃa"), Said("עֶשֶׂר", "э́сэр"),
    ]
    private static let teens = [
        Said("אַחַת", "аха́т"), Said("שְׁתֵּים", "штэйм", voice: "שְׁתֵּיְם"), Said("שְׁלוֹשׁ", "шлош"), Said("אַרְבַּע", "арба́"), Said("חֲמֵשׁ", "хамэ́ш"),
        Said("שֵׁשׁ", "шэш"), Said("שְׁבַע", "шва"), Said("שְׁמוֹנֶה", "шмонэ́"), Said("תְּשַׁע", "тша"),
    ].map { $0 + Said("עֶשְׂרֵה", "эсрэ́") }
    private static let masculineUnits = [
        Said("אֶחָד", "эха́д"), Said("שְׁנַיִם", "шна́йим"), Said("שְׁלוֹשָׁה", "шлоша́"), Said("אַרְבָּעָה", "арбаа́"), Said("חֲמִשָּׁה", "хамиша́"),
        Said("שִׁשָּׁה", "шиша́"), Said("שִׁבְעָה", "шива́"), Said("שְׁמוֹנָה", "шмона́"), Said("תִּשְׁעָה", "тиша́"), Said("עֲשָׂרָה", "асара́"),
    ]
    private static let masculineTeens = ([Said("אַחַד", "аха́д"), Said("שְׁנֵים", "шнэйм", voice: "שְׁנֵיְם")] + masculineUnits[2...8])
        .map { $0 + Said("עָשָׂר", "аса́р") }
    private static let masculineOrdinals = [
        Said("רִאשׁוֹן", "ришо́н"), Said("שֵׁנִי", "шэни́"), Said("שְׁלִישִׁי", "шлиши́"), Said("רְבִיעִי", "рэвии́"), Said("חֲמִישִׁי", "хамиши́"),
        Said("שִׁשִּׁי", "шиши́"), Said("שְׁבִיעִי", "швии́"), Said("שְׁמִינִי", "шмини́"), Said("תְּשִׁיעִי", "тшии́"), Said("עֲשִׂירִי", "асири́"),
    ]
    private static let ordinals = [
        Said("רִאשׁוֹנָה", "ришона́"), Said("שְׁנִיָּה", "шния́"), Said("שְׁלִישִׁית", "шлиши́т"), Said("רְבִיעִית", "рэвии́т"), Said("חֲמִישִׁית", "хамиши́т"),
        Said("שִׁשִּׁית", "шиши́т"), Said("שְׁבִיעִית", "швии́т"), Said("שְׁמִינִית", "шмини́т"), Said("תְּשִׁיעִית", "тшии́т"), Said("עֲשִׂירִית", "асири́т"),
    ]
    private static let tens = [
        Said("עֶשְׂרִים", "эсри́м"), Said("שְׁלוֹשִׁים", "шлоши́м"), Said("אַרְבָּעִים", "арбаи́м"), Said("חֲמִשִּׁים", "хамиши́м"),
        Said("שִׁשִּׁים", "шиши́м"), Said("שִׁבְעִים", "шиви́м"), Said("שְׁמוֹנִים", "шмони́м"), Said("תִּשְׁעִים", "тиши́м"),
    ]
    private static let hundreds = [Said("מֵאָה", "мэа́"), Said("מָאתַיִם", "мата́йим", sound: "ma.ˈta.jim")] + [
        ("שְׁלוֹשׁ", "шлош"), ("אַרְבַּע", "арба́"), ("חֲמֵשׁ", "хамэ́ш"), ("שֵׁשׁ", "шэш"), ("שְׁבַע", "шва"), ("שְׁמוֹנֶה", "шмонэ́"), ("תְּשַׁע", "тша"),
    ].map { Said($0, $1) + Said("מֵאוֹת", "мэо́т") }
    private static let thousands = [Said("אֶלֶף", "э́лэф"), Said("אַלְפַּיִם", "алпа́йим")] + [
        ("שְׁלוֹשֶׁת", "шло́шэт"), ("אַרְבַּעַת", "арба́ат"), ("חֲמֵשֶׁת", "хамэ́шэт"), ("שֵׁשֶׁת", "шэ́шэт"), ("שִׁבְעַת", "шива́т"),
        ("שְׁמוֹנַת", "шмона́т"), ("תִּשְׁעַת", "тиша́т"),
    ].map { Said($0, $1) + Said("אֲלָפִים", "алафи́м") }
}

/// Буквы как цифры: א это 1, כ״ג это 23.
public enum LetterNumber {
    /// Названия букв для голоса, записаны по звуку: на экране вместо них сами буквы.
    private static let letters: [(value: Int, letter: String, name: Said)] = [
        (400, "ת", Said("תָּו", "тав")), (300, "ש", Said("שִׁין", "шин")), (200, "ר", Said("רֵיְשׁ", "рэйш")), (100, "ק", Said("קוּף", "куф")),
        (90, "צ", Said("צָדִי", "ца́ди", sound: "ˈt͡sa.di")), (80, "פ", Said("פֵּי", "пэй")), (70, "ע", Said("עַיִן", "а́йин", sound: "ˈa.jin")), (60, "ס", Said("סָמֶךְ", "са́мэх", sound: "ˈsa.meχ")),
        (50, "נ", Said("נוּן", "нун")), (40, "מ", Said("מֵם", "мэм")), (30, "ל", Said("לָמֶד", "ла́мэд", sound: "ˈla.med")), (20, "כ", Said("כַּף", "каф")),
        (10, "י", Said("יוּד", "юд")), (9, "ט", Said("טֵית", "тэт")), (8, "ח", Said("חֵית", "хэт")), (7, "ז", Said("זַיִן", "за́йин", sound: "ˈza.jin")),
        (6, "ו", Said("בַב", "вав")), (5, "ה", Said("הֵי", "hэй")), (4, "ד", Said("דָּלֶת", "да́лэт", sound: "ˈda.let")), (3, "ג", Said("גִּימֶל", "ги́мэл", sound: "ˈgi.mel")),
        (2, "ב", Said("בֵּית", "бэт")), (1, "א", Said("אָלֶף", "а́лэф", sound: "ˈa.lef")),
    ]

    public static let singles = letters.map(\.value).sorted()

    /// Слагаемые по порядку букв. 15 и 16 это 9 + 6 и 9 + 7.
    public static func parts(_ number: Int) -> [Int] {
        precondition((1...799).contains(number))
        var rest = number, out: [Int] = []
        while rest > 0 {
            if rest == 15 || rest == 16 { return out + [9, rest - 9] }
            let value = letters.first { $0.value <= rest }!.value
            out.append(value)
            rest -= value
        }
        return out
    }

    /// Одна буква с герешем: ז׳. Несколько с гершаимом перед последней: כ״ג.
    public static func text(_ number: Int) -> String {
        let all = parts(number).map { value in letters.first { $0.value == value }!.letter }
        return all.count == 1 ? all[0] + "׳" : all.dropLast().joined() + "״" + all.last!
    }

    /// Названия букв. Запятые дают голосу паузы.
    public static func names(_ number: Int) -> Said {
        let all = parts(number).map { value in letters.first { $0.value == value }!.name }
        return Said(all.map(\.hebrew).joined(separator: ", "), all.map(\.reading).joined(separator: ", "),
                    voice: all.map(\.voice).joined(separator: ", "))
    }
}
