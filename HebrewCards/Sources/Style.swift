import SwiftUI
import UIKit

extension Color {
    static let page = dynamic(0xF3F5FA, 0x10141F)
    static let panel = dynamic(0xFFFFFF, 0x1D2333)
    static let ink = dynamic(0x16203A, 0xEEF1F8)
    static let muted = dynamic(0x5A6478, 0xA3ACC0)
    static let link = dynamic(0x2A3FB0, 0x9DADFF)
    static let primaryFill = dynamic(0x2A3FB0, 0x4A60DA)
    static let exception = dynamic(0xB23A0E, 0xFF9A6E)

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

private extension UIColor {
    convenience init(hex: Int) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Иврит отдельным `Text`: своё направление и язык для VoiceOver.
struct HebrewText: View {
    let text: String
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    /// Номера букв, выделенных цветом.
    private let marked: Set<Int>

    init(_ text: String, size: CGFloat, weight: Font.Weight = .medium, relativeTo style: Font.TextStyle = .largeTitle, marked: Set<Int> = []) {
        self.text = text
        self.weight = weight
        self.marked = marked
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    var body: some View {
        Text(attributed)
            .font(.system(size: size, weight: weight))
            .minimumScaleFactor(0.3)
            .environment(\.layoutDirection, .rightToLeft)
    }

    private var attributed: AttributedString {
        var string = AttributedString(text)
        string.languageIdentifier = "he"
        for (i, index) in string.characters.indices.enumerated() where marked.contains(i) {
            string[index..<string.characters.index(after: index)].foregroundColor = .exception
        }
        return string
    }
}
