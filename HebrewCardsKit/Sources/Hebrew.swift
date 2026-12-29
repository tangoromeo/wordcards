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

    private static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0591...0x05BD, 0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7: true
        default: false
        }
    }
}
