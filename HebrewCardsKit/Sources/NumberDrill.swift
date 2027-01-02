import Foundation

/// Упражнения раздела «Числа».
public enum NumberExercise: String, CaseIterable, Sendable {
    /// 17 → сказать на иврите.
    case say
    /// Услышать и набрать цифрами.
    case hear
    /// 7 + 5 → сказать пример целиком.
    case sums
    /// 3 · книга → сказать с предметом.
    case items
    /// כ״ג → набрать 23.
    case readLetters
    /// 23 → вспомнить כ״ג.
    case writeLetters

    /// Ответ набирают цифрами, и приложение проверяет его само.
    public var isTyped: Bool { self == .hear || self == .readLetters }
    public var isAboutLetters: Bool { self == .readLetters || self == .writeLetters }
}

public enum NumberLevel: String, CaseIterable, Sendable { case ten, teens, tens, hundreds, thousands }

public enum ItemLevel: String, CaseIterable, Sendable { case ten, teens, tens }

public enum LetterLevel: String, CaseIterable, Sendable { case singles, tens, hundreds }

public struct NumberTask: Equatable, Sendable {
    /// Число, о котором спрашивают. В примере это результат.
    public let number: Int
    /// Цифрами или знаками: «17», «7 + 5», «כ״ג».
    public let question: String
    /// Произносимый ответ. У букв это их названия.
    public let said: Said
    /// Что показать в ответе: у примера равенство, у букв слагаемые, у предмета его род.
    public let note: String?
    public var item: Countable?
}

/// Задания без конца. На карточки и срок повторения не влияет, между занятиями ничего не помнит.
public struct NumberDrill {
    private let exercise: NumberExercise
    private let level: NumberLevel
    private let letters: LetterLevel
    private let items: [Countable]
    private let itemLevel: ItemLevel
    private var recent: [String] = []
    /// Ошибки и через сколько заданий их повторить.
    private var missed: [(task: NumberTask, wait: Int)] = []
    static let repeatAfter = 3
    private static let recentCount = 5

    public init(_ exercise: NumberExercise, level: NumberLevel, letters: LetterLevel, items: [Countable] = [], itemLevel: ItemLevel = .ten) {
        precondition(exercise != .items || items.count >= Countable.needed)
        self.exercise = exercise
        self.level = level
        self.letters = letters
        self.items = items
        self.itemLevel = itemLevel
    }

    public mutating func next() -> NumberTask {
        var generator = SystemRandomNumberGenerator()
        return next(using: &generator)
    }

    mutating func next(using generator: inout some RandomNumberGenerator) -> NumberTask {
        for i in missed.indices { missed[i].wait -= 1 }
        let task: NumberTask
        if let i = missed.firstIndex(where: { $0.wait < 0 }) {
            task = missed.remove(at: i).task
        } else {
            var made = make(using: &generator)
            while recent.contains(made.question) || missed.contains(where: { $0.task == made }) { made = make(using: &generator) }
            task = made
        }
        recent = (recent + [task.question]).suffix(Self.recentCount)
        return task
    }

    public mutating func miss(_ task: NumberTask) { missed.append((task, Self.repeatAfter)) }

    private func make(using generator: inout some RandomNumberGenerator) -> NumberTask {
        switch exercise {
        case .say, .hear:
            let number = number(using: &generator)
            return NumberTask(number: number, question: String(number), said: HebrewNumber.feminine(number), note: nil)
        case .sums:
            return sum(using: &generator)
        case .items:
            let number = itemNumber(using: &generator), item = items.randomElement(using: &generator)!
            return NumberTask(number: number, question: "\(number) · \(item.ru)", said: item.counted(number), note: item.note(number), item: item)
        case .readLetters, .writeLetters:
            let number = letterNumber(using: &generator), parts = LetterNumber.parts(number)
            var note = parts.count > 1 ? parts.map(String.init).joined(separator: " + ") : nil
            if number % 100 == 15 || number % 100 == 16 { note! += ", а не 10 + \(number % 10)" }
            return NumberTask(number: number, question: exercise == .readLetters ? LetterNumber.text(number) : String(number),
                              said: LetterNumber.names(number), note: note)
        }
    }

    private func number(using generator: inout some RandomNumberGenerator) -> Int {
        // Круглых при равных шансах почти не было бы.
        let round = Int.random(in: 0..<4, using: &generator) == 0
        switch level {
        case .ten: return Int.random(in: 0...10, using: &generator)
        case .teens: return Int.random(in: 11...19, using: &generator)
        case .tens: return round ? 10 * Int.random(in: 2...9, using: &generator) : Int.random(in: 20...99, using: &generator)
        case .hundreds: return round ? 100 * Int.random(in: 1...9, using: &generator) : Int.random(in: 100...999, using: &generator)
        case .thousands: return round ? 100 * Int.random(in: 10...99, using: &generator) : Int.random(in: 1000...9999, using: &generator)
        }
    }

    private func itemNumber(using generator: inout some RandomNumberGenerator) -> Int {
        // 1 и 2 ведут себя не как остальные, их показывать чаще. Как и круглые.
        let special = Int.random(in: 0..<3, using: &generator) == 0
        switch itemLevel {
        case .ten: return special ? Int.random(in: 1...2, using: &generator) : Int.random(in: 3...10, using: &generator)
        case .teens: return Int.random(in: 11...19, using: &generator)
        case .tens: return special ? 10 * Int.random(in: 2...9, using: &generator) : Int.random(in: 20...99, using: &generator)
        }
    }

    private func letterNumber(using generator: inout some RandomNumberGenerator) -> Int {
        switch letters {
        case .singles: return LetterNumber.singles.randomElement(using: &generator)!
        case .tens:
            // 15 и 16 пишут не по правилу, их показывать чаще.
            return Int.random(in: 0..<8, using: &generator) == 0 ? Int.random(in: 15...16, using: &generator) : Int.random(in: 11...99, using: &generator)
        case .hundreds: return Int.random(in: 101...799, using: &generator)
        }
    }

    /// Числа такие, чтобы считать было легко: трудным должен быть иврит.
    private func sum(using generator: inout some RandomNumberGenerator) -> NumberTask {
        let (limit, scale) = switch level {
        case .ten: (10, 1)
        case .teens: (20, 1)
        case .tens: (99, 1)
        case .hundreds: (99, 10)
        case .thousands: (99, 100)
        }
        func random(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &generator) }
        switch random(0...3) {
        case 0, 1:
            // Большое число и однозначное либо круглое.
            let total = random(max(3, limit / 3)...limit)
            let b = limit > 20 && total > 20 && random(0...1) == 0 ? 10 * random(1...(total - 1) / 10) : random(1...min(9, total - 1))
            let a = total - b
            return random(0...1) == 0
                ? task(a * scale, "+", b * scale, total * scale) : task(total * scale, "−", b * scale, a * scale)
        default:
            let a = random(2...min(10, limit / 2)), b = random(2...min(10, limit / a))
            return random(0...1) == 0 ? task(a * scale, "×", b, a * b * scale) : task(a * b * scale, ":", b, a * scale)
        }
    }

    private func task(_ a: Int, _ sign: String, _ b: Int, _ result: Int) -> NumberTask {
        let first = HebrewNumber.feminine(a), second = HebrewNumber.feminine(b)
        let action = switch sign {
        case "+": Said("וְעוֹד", "вэо́д") + second
        case "−": Said("פָּחוֹת", "пахо́т") + second
        case "×": Said("כָּפוּל", "кафу́л") + second
        default: Said("לְחַלֵּק", "лэхалэ́к") + HebrewNumber.to(second)
        }
        return NumberTask(number: result, question: "\(a) \(sign) \(b)", said: first + action + Said("שָׁוֶה", "шавэ́") + HebrewNumber.feminine(result),
                          note: "\(a) \(sign) \(b) = \(result)")
    }
}
