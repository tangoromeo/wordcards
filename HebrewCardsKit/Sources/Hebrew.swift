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

    private static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0591...0x05BD, 0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7: true
        default: false
        }
    }
}
