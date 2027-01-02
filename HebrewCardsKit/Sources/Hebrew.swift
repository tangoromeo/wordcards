import Foundation

public enum Hebrew {
    /// Убрать огласовки и знаки кантилляции; макаф (־) остаётся.
    public static func plain(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars where !isMark(scalar) {
            out.append(scalar)
        }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Одно слово в полном и кратком написании: תיירת и תַּיֶּרֶת. Лишние י и ו не в счёт.
    static func sameLetters(_ a: String, _ b: String) -> Bool {
        func bare(_ text: String) -> String { plain(text).filter { $0 != "י" && $0 != "ו" } }
        return bare(a) == bare(b)
    }

    public static func hasNikud(_ text: String) -> Bool {
        text.decomposedStringWithCanonicalMapping.unicodeScalars.contains(where: isMark)
    }

    public static func hasLetters(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x05D0...0x05EA).contains($0.value) }
    }

    /// Огласовки противоречат друг другу. Пропущенная огласовка и дагеш не в счёт,
    /// разные написания (полное и краткое) сравнить нельзя.
    public static func conflicts(_ a: String, _ b: String) -> Bool {
        let (x, y) = (vowels(a), vowels(b))
        guard x.map(\.letter) == y.map(\.letter) else { return false }
        return zip(x, y).contains { !$0.marks.isEmpty && !$1.marks.isEmpty && $0.marks != $1.marks }
    }

    /// Огласовки читаются по-разному. ָ и ַ, ֵ и ֶ на слух одинаковы и не в счёт, как и всё, что не написано.
    public static func soundsDifferent(_ a: String, _ b: String) -> Bool {
        let (x, y) = (sounds(a), sounds(b))
        guard x.map(\.letter) == y.map(\.letter) else { return false }
        return zip(x, y).contains {
            !$0.vowel.isEmpty && !$1.vowel.isEmpty && $0.vowel.isDisjoint(with: $1.vowel)
                || $0.shin != nil && $1.shin != nil && $0.shin != $1.shin
        }
    }

    /// Как может звучать каждая буква: гласная (пусто: не написана) и точка у ש.
    private static func sounds(_ text: String) -> [(letter: UInt32, vowel: Set<Character>, shin: UInt32?)] {
        var out: [(letter: UInt32, vowel: Set<Character>, shin: UInt32?)] = []
        var dagesh: Set<Int> = []
        for value in text.decomposedStringWithCanonicalMapping.unicodeScalars.map(\.value) {
            if case 0x05D0...0x05EA = value {
                out.append((value, [], nil))
                continue
            }
            guard let last = out.indices.last else { continue }
            switch value {
            case 0x05B0: out[last].vowel.formUnion(["-", "э"]) // шва: молчит или короткое «э»
            case 0x05B1, 0x05B5, 0x05B6: out[last].vowel.insert("э")
            case 0x05B2, 0x05B7, 0x05B8: out[last].vowel.insert("а")
            case 0x05C7: out[last].vowel.formUnion(["а", "о"]) // краткий камац пишут тем же значком, что ָ
            case 0x05B3, 0x05B9, 0x05BA: out[last].vowel.insert("о")
            case 0x05B4: out[last].vowel.insert("и")
            case 0x05BB: out[last].vowel.insert("у")
            case 0x05C1, 0x05C2: out[last].shin = value
            case 0x05BC: dagesh.insert(last)
            default: break
            }
        }
        // וּ без своей гласной это «у».
        for i in dagesh where out[i].letter == 0x05D5 && out[i].vowel.isEmpty { out[i].vowel = ["у"] }
        return out
    }

    private static func vowels(_ text: String) -> [(letter: UInt32, marks: Set<UInt32>)] {
        var out: [(letter: UInt32, marks: Set<UInt32>)] = []
        for value in text.decomposedStringWithCanonicalMapping.unicodeScalars.map(\.value) {
            switch value {
            case 0x05D0...0x05EA: out.append((value, []))
            case 0x05B0...0x05BB where !out.isEmpty: out[out.count - 1].marks.insert(value == 0x05BA ? 0x05B9 : value)
            case 0x05C7 where !out.isEmpty: out[out.count - 1].marks.insert(0x05B8)
            default: break
            }
        }
        return out
    }

    /// Слово с артиклем и его чтение: הַסֵּפֶר, הָעִיר, הֶחָתוּל.
    public static func withArticle(_ text: String, reading: String) -> (text: String, reading: String) {
        let text = text.precomposedStringWithCanonicalMapping, sounds = Array(reading.decomposedStringWithCanonicalMapping.unicodeScalars)
        let vowelPlaces = sounds.indices.filter { "аэиоуеяюё".unicodeScalars.contains(sounds[$0]) }
        let isStressed = vowelPlaces.count == 1 || vowelPlaces.first.map { $0 + 1 < sounds.count && sounds[$0 + 1].value == 0x301 } == true
        // В одном слоге ударение не пишут, с артиклем слогов уже два.
        var marked = String.UnicodeScalarView(sounds)
        if vowelPlaces.count == 1, !sounds.contains(where: { $0.value == 0x301 }) {
            marked.insert("\u{301}", at: marked.index(marked.startIndex, offsetBy: vowelPlaces[0] + 1))
        }
        let read = String(marked).precomposedStringWithCanonicalMapping
        // С артиклем меняется гласная самого слова.
        let changed = ["אֶרֶץ": ("הָאָרֶץ", "hаа́рэц"), "הַר": ("הָהָר", "hаhа́р"), "חַג": ("הֶחָג", "hэха́г"), "עַם": ("הָעָם", "hаа́м")]
        if let known = changed.first(where: { $0.key.precomposedStringWithCanonicalMapping == text }) { return known.value }

        var scalars = Array(text.decomposedStringWithCanonicalMapping.unicodeScalars)
        let end = scalars.dropFirst().firstIndex { (0x05D0...0x05EA).contains($0.value) } ?? scalars.count
        let marks = Set(scalars[..<end].dropFirst().map(\.value))
        // Краткий ָ читается «о» и артикль не меняет.
        let isLongA = marks.contains(0x05B8) && vowelSounds(reading).first == "а"
        let article: (String, String)
        switch scalars[0] {
        case "א", "ר": article = ("הָ", "hа")
        case "ע": article = isLongA && !isStressed ? ("הֶ", "hэ") : ("הָ", "hа")
        case "ה": article = isLongA ? (isStressed ? ("הָ", "hа") : ("הֶ", "hэ")) : ("הַ", "hа")
        case "ח": article = isLongA || marks.contains(0x05B3) ? ("הֶ", "hэ") : ("הַ", "hа")
        default:
            article = ("הַ", "hа")
            // В остальных буквах после артикля точка, кроме יְ.
            if !marks.contains(0x05BC), !(scalars[0] == "י" && marks.contains(0x05B0)) { scalars.insert("\u{5BC}", at: 1) }
        }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return ((article.0 + String(out)).precomposedStringWithCanonicalMapping, article.1 + read)
    }

    /// Текст для голоса. ָ он всегда читает «а», ֳ после него тоже, поэтому там, где звучит «о», пишется וֹ: один холам
    /// без ו он слышит не во всех словах (צׇהֳרַיִם, כׇּלְשֶׁהוּ).
    /// Какой ָ читается «о», видно по чтению: מָחֳרָתַיִם мохората́йим.
    public static func spoken(_ text: String, reading: String?) -> String {
        let scalars = Array(text.decomposedStringWithCanonicalMapping.unicodeScalars)
        var heard = Set(scalars.indices.filter { [0x05B3, 0x05C7].contains(scalars[$0].value) })
        let places = scalars.indices.filter { (0x05B0...0x05BB).contains(scalars[$0].value) || scalars[$0].value == 0x05C7 || isShuruk(scalars, $0) }
        if let reading, let sounds = match(places.map { scalars[$0].value }, vowelSounds(reading)) {
            for (i, sound) in zip(places, sounds) where scalars[i].value == 0x05B8 && sound == "о" { heard.insert(i) }
        }
        var out = String.UnicodeScalarView(), pending = false
        for (i, scalar) in scalars.enumerated() {
            // ו встаёт после всех знаков буквы: у неё ещё могут быть дагеш и точка ש.
            if pending && !isMark(scalar) {
                out.append(contentsOf: "\u{5D5}\u{5B9}".unicodeScalars)
                pending = false
            }
            if heard.contains(i) { pending = true } else { out.append(scalar) }
        }
        if pending { out.append(contentsOf: "\u{5D5}\u{5B9}".unicodeScalars) }
        return String(out).precomposedStringWithCanonicalMapping
    }

    /// וּ без своей гласной.
    private static func isShuruk(_ scalars: [Unicode.Scalar], _ i: Int) -> Bool {
        guard scalars[i].value == 0x05BC, i > 0, scalars[i - 1].value == 0x05D5 else { return false }
        return i + 1 == scalars.count || !(0x05B0...0x05BB).contains(scalars[i + 1].value)
    }

    private static func vowelSounds(_ reading: String) -> [Character] {
        let same: [Character: Character] = ["я": "а", "ё": "о", "ю": "у", "е": "э"]
        // По скалярам: «а» с ударением для строки один символ.
        return reading.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars.map(Character.init)
            .map { same[$0] ?? $0 }.filter { "аэиоу".contains($0) }
    }

    /// Какой гласной чтения отвечает каждый знак; nil: не сошлось. Шва может молчать.
    private static func match(_ marks: [UInt32], _ sounds: [Character]) -> [Character?]? {
        guard let mark = marks.first else { return sounds.isEmpty ? [] : nil }
        let fits: [Character] = switch mark {
        case 0x05B0: ["э"]
        case 0x05B1, 0x05B5, 0x05B6: ["э"]
        case 0x05B2, 0x05B7: ["а"]
        case 0x05B8: ["а", "о"]
        case 0x05B3, 0x05B9, 0x05BA, 0x05C7: ["о"]
        case 0x05B4: ["и"]
        default: ["у"]
        }
        if let sound = sounds.first, fits.contains(sound), let rest = match(Array(marks.dropFirst()), Array(sounds.dropFirst())) {
            return [sound] + rest
        }
        if mark == 0x05B0, let rest = match(Array(marks.dropFirst()), sounds) { return [nil] + rest }
        return nil
    }

    private static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0591...0x05BD, 0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7: true
        default: false
        }
    }
}
