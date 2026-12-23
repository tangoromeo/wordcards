import Foundation

/// Слово в проверке «Уже знаю»: правильный вариант или похожее на него.
public struct QuizWord: Identifiable, Sendable, Equatable {
    public var id: String
    public var plain: String
    public var vocalized: String?
    public var translit: String?
    public var ru: [String]
    public var kind: WordKind
    public var rank: Int?
    /// Своя карточка. У слов из справочника её нет.
    public var word: UUID?
    var en: [String] = []

    /// На кнопке один перевод: длинный список выдал бы правильный ответ.
    public var title: String { ru.first ?? "" }
}

/// Подбор неправильных вариантов (ТЗ, раздел 5).
enum Similar {
    /// Три неправильных варианта: похожие свои слова, похожие из справочника, затем просто та же часть речи.
    static func options(for target: QuizWord, own: [QuizWord], dictionary: [QuizWord]) -> [QuizWord] {
        var used = meanings(target), english = Set(target.en), spellings: Set = [target.plain], picked: [QuizWord] = []
        func take(_ words: [QuizWord]) {
            for word in words where picked.count < Config.wrongOptions {
                let ru = meanings(word)
                guard !ru.isEmpty, ru.isDisjoint(with: used), english.isDisjoint(with: word.en), !spellings.contains(word.plain)
                else { continue }
                picked.append(word)
                used.formUnion(ru)
                english.formUnion(word.en)
                spellings.insert(word.plain)
            }
        }
        take(near(target, own))
        take(near(target, dictionary))
        if picked.count < Config.wrongOptions {
            let all = (own + dictionary).map { ($0, $0.kind == target.kind ? 0 : 1, gap(target, $0)) }
            take(all.sorted { ($0.1, $0.2, $0.0.id) < ($1.1, $1.2, $1.0.id) }.map(\.0))
        }
        return picked
    }

    /// Похожие по написанию, ближайшие первыми. Другая часть речи и другая длина отодвигают слово назад.
    private static func near(_ target: QuizWord, _ words: [QuizWord]) -> [QuizWord] {
        let letters = Array(target.plain)
        var found: [(word: QuizWord, score: Double, gap: Int)] = []
        for word in words {
            let other = Array(word.plain)
            guard abs(other.count - letters.count) <= Int(Config.similarDistance) else { continue }
            let distance = distance(letters, other)
            guard distance <= Config.similarDistance, distance < Double(max(letters.count, other.count)) else { continue }
            let score = distance + (word.kind == target.kind ? 0 : 1) + (other.count == letters.count ? 0 : 0.5)
            found.append((word, score, gap(target, word)))
        }
        return found.sorted { ($0.score, $0.gap, $0.word.id) < ($1.score, $1.gap, $1.word.id) }.map(\.word)
    }

    private static func gap(_ a: QuizWord, _ b: QuizWord) -> Int { abs((a.rank ?? 3000) - (b.rank ?? 3000)) }

    private static func meanings(_ word: QuizWord) -> Set<String> {
        Set(word.ru.flatMap(Store.meanings).map { $0.replacing("ё", with: "е") })
    }

    private static let lookalikes: [Set<Character>] = [["ר", "ד"], ["ה", "ח"], ["ו", "ן"], ["כ", "ב"]]

    /// Расстояние Левенштейна, замена похожих букв стоит 0,5.
    static func distance(_ a: [Character], _ b: [Character]) -> Double {
        var previous = (0...b.count).map(Double.init)
        for (i, x) in a.enumerated() {
            var row = [Double(i + 1)]
            for (j, y) in b.enumerated() {
                let change = x == y ? 0 : lookalikes.contains { $0.contains(x) && $0.contains(y) } ? 0.5 : 1
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + change))
            }
            previous = row
        }
        return previous[b.count]
    }
}

/// Проверка «Уже знаю»: слово без огласовок и четыре перевода.
public struct KnownQuiz: Sendable, Equatable {
    public var target: QuizWord
    public var options: [QuizWord]
}

/// Итог проверки. Живёт, пока он на экране: отменяются сразу оба слова.
public struct QuizResult {
    public let target: QuizWord
    /// nil: «Не помню».
    public let picked: QuizWord?
    /// Сколько дней до следующей проверки, если ответ верный.
    public let days: Int?
    let log: ReviewLog
    let confused: (card: Card, before: CardState)?

    public var isRight: Bool { picked?.id == target.id }
    public var bothReturn: Bool { confused != nil }
}

extension Store {
    /// Проверка для карточки «Уже знаю». nil: карточка обычная.
    public func quiz(for card: Card) throws -> KnownQuiz? {
        guard card.type == .recognize, card.state.status == .known, let word = card.word else { return nil }
        let words = try words()
        let target = quizWord(word)
        let own = words.filter { $0.id != word.id && $0.needsCheck == nil && ($0.kind == .pattern) == (word.kind == .pattern) }
            .map(quizWord)
        let refs = Set(words.compactMap(\.lemmaRef)), plains = Set(words.map(\.plain))
        let lemmas = (dictionary?.frequent(limit: 3000) ?? []).filter {
            !refs.contains($0.ref) && !plains.contains($0.plain) && $0.ru?.hasPrefix("-") == false
        }
        let wrong = Similar.options(for: target, own: own, dictionary: lemmas.map(quizWord))
        guard wrong.count == Config.wrongOptions else { return nil }
        return KnownQuiz(target: target, options: (wrong + [target]).shuffled())
    }

    /// Ответ на проверку. `picked` nil: «Не помню».
    public func answer(_ card: Card, quiz: KnownQuiz, picked: QuizWord?, now: Date = .now, spread: Double? = nil) throws -> QuizResult {
        guard picked?.id != quiz.target.id else {
            let log = try answer(card, .good, now: now, spread: spread)
            return QuizResult(target: quiz.target, picked: picked, days: card.state.due.map { day.days(from: now, to: $0) },
                              log: log, confused: nil)
        }
        var confused: (card: Card, before: CardState)?
        // Не начатое слово своей очереди не меняет: его ещё не учили.
        if let id = picked?.word, let other = try words().first(where: { $0.id == id })?.card(.recognize), other.state.status != .new {
            confused = (other, other.state)
            other.state.due = min(other.state.due ?? now, now)
        }
        // Сохраняет и срок перепутанного слова.
        let log = try answer(card, .again, now: now)
        return QuizResult(target: quiz.target, picked: picked, days: nil, log: log, confused: confused)
    }

    /// Вернуть оба слова как было до проверки.
    public func undo(_ result: QuizResult) throws -> Card? {
        if let (card, before) = result.confused { card.state = before }
        return try undo(result.log)
    }

    private func quizWord(_ word: Word) -> QuizWord {
        QuizWord(id: word.id.uuidString, plain: word.plain, vocalized: word.vocalized, translit: word.translit, ru: word.ru,
                 kind: word.kind, rank: word.rank, word: word.id, en: word.lemmaRef.flatMap { dictionary?.lemma($0)?.en } ?? [])
    }

    private func quizWord(_ lemma: Lemma) -> QuizWord {
        var draft = WordDraft()
        draft.ru = lemma.ru ?? ""
        return QuizWord(id: lemma.ref, plain: lemma.plain, vocalized: lemma.vocalized, translit: lemma.reading,
                        ru: draft.translations, kind: lemma.kind, rank: lemma.rank, en: lemma.en)
    }
}
