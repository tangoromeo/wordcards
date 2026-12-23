import HebrewCardsKit
import SwiftUI

/// Проверка «Уже знаю»: слово без огласовок, четыре перевода и «Не помню».
struct QuizView: View {
    let quiz: KnownQuiz
    let pick: (QuizWord?) -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Text("Ты отметил, что знаешь").font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        HebrewText(quiz.target.plain, size: 112).lineLimit(1).accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxHeight: .infinity)
                    VStack(spacing: 10) {
                        ForEach(quiz.options) { option in
                            Button { pick(option) } label: {
                                Text(option.title)
                                    .font(.title3.weight(.medium))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, minHeight: 64)
                                    .background(Color.panel, in: .rect(cornerRadius: 20))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                        Button { pick(nil) } label: {
                            Text("Не помню")
                                .font(.body)
                                .foregroundStyle(Color.muted)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct QuizResultView: View {
    let result: QuizResult
    let undo: () -> Void
    let next: () -> Void

    /// Чужое слово, которое выбрали.
    private var wrong: QuizWord? { result.isRight ? nil : result.picked }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    Text(verdict)
                        .font(.title.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 12) {
                        panel(result.target, comparedTo: wrong)
                        if let wrong { panel(wrong, comparedTo: result.target) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Text(after).font(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        HStack(spacing: 12) {
            button("Отменить", fill: .panel, text: .ink, action: undo)
            button("Дальше", fill: .primaryFill, text: .white, action: next)
        }
        .padding(.top, 12)
        .onAppear { AccessibilityNotification.Announcement(verdict).post() }
    }

    private var verdict: String {
        if result.isRight { return "Верно" }
        guard let wrong else { return "Это \(name(result.target))" }
        return "Это \(name(result.target)), а не \(name(wrong))"
    }

    private func name(_ word: QuizWord) -> String { word.kind == .noun ? word.title : "«\(word.title)»" }

    private var after: String {
        if let days = result.days { return "Следующая проверка через \(Self.interval(days))" }
        return result.bothReturn ? "Оба слова вернутся в повторение" : "Слово вернётся в повторение"
    }

    /// До двух месяцев в днях, дальше в месяцах.
    private static func interval(_ days: Int) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru")
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        let months = Int((Double(days) / 30.4).rounded())
        return formatter.string(from: days < 60 ? DateComponents(day: days) : DateComponents(month: months)) ?? ""
    }

    private func panel(_ word: QuizWord, comparedTo other: QuizWord?) -> some View {
        VStack(spacing: 6) {
            HebrewText(word.vocalized ?? word.plain, size: 60, marked: other.map { Self.marks(word, $0) } ?? []).lineLimit(1)
            if let translit = word.translit { Text(translit).font(.callout).foregroundStyle(Color.muted) }
            Text(word.ru.joined(separator: ", ")).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 8)
        .frame(maxWidth: 220, maxHeight: .infinity)
        .background(Color.panel, in: .rect(cornerRadius: 20))
        .overlay {
            if other != nil, word.id == result.target.id { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.link, lineWidth: 2) }
        }
        .accessibilityElement(children: .combine)
    }

    /// Номера букв, которых нет во втором слове на том же месте.
    private static func marks(_ word: QuizWord, _ other: QuizWord) -> Set<Int> {
        func letters(_ word: QuizWord) -> [String] { (word.vocalized ?? word.plain).map { Hebrew.plain(String($0)) } }
        return Set(letters(word).difference(from: letters(other)).insertions.map {
            if case .insert(let offset, _, _) = $0 { offset } else { -1 }
        })
    }

    private func button(_ title: String, fill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title3.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(fill, in: .rect(cornerRadius: 20))
                .foregroundStyle(text)
        }
    }
}
