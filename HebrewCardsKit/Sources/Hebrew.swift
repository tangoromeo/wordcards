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
