import Foundation

public enum Rating: Int, Codable, Sendable {
    case again = 1
    case good = 3
}

public enum Phase: String, Codable, Sendable {
    case learning, review, relearning
}

/// Состояние памяти карточки.
public struct Memory: Codable, Equatable, Sendable {
    public var stability: Double
    public var difficulty: Double
    public var phase: Phase
    public var step: Int
}

public enum Interval: Equatable, Sendable {
    case minutes(Int)
    case days(Int)
}

/// FSRS-6 по формулам py-fsrs 6.3.4 (MIT, Open Spaced Repetition), только для `again` и `good`.
/// Сверяется с эталоном в `FSRSTests`. Случайный разброс интервалов выключен.
public enum FSRS {
    static let w = [
        0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
        1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
    ]
    static let desiredRetention = 0.9
    static let learningSteps = [1, 10]
    static let relearningSteps = [10]
    static let maximumInterval = 36500.0

    static let decay = -w[20]
    static let factor = pow(0.9, 1 / decay) - 1

    /// Вероятность вспомнить через `elapsedDays` дней.
    public static func retrievability(stability: Double, elapsedDays: Int) -> Double {
        pow(1 + factor * Double(max(0, elapsedDays)) / stability, decay)
    }

    public static func review(_ memory: Memory?, rating: Rating, elapsedDays: Int) -> (Memory, Interval) {
        guard var next = memory else {
            let new = Memory(
                stability: w[rating.rawValue - 1],
                difficulty: clamp(initialDifficulty(rating.rawValue)),
                phase: .learning, step: 0)
            return schedule(new, rating: rating)
        }
        if elapsedDays < 1 {
            next.stability = shortTermStability(next.stability, rating)
        } else {
            let r = retrievability(stability: next.stability, elapsedDays: elapsedDays)
            next.stability = rating == .again
                ? forgetStability(next.difficulty, next.stability, r)
                : recallStability(next.difficulty, next.stability, r)
        }
        next.stability = max(next.stability, 0.001)
        next.difficulty = nextDifficulty(next.difficulty, rating)
        return schedule(next, rating: rating)
    }

    private static func schedule(_ memory: Memory, rating: Rating) -> (Memory, Interval) {
        var next = memory
        switch (memory.phase, rating) {
        case (.review, .again):
            next.phase = .relearning
            next.step = 0
            return (next, .minutes(relearningSteps[0]))
        case (.review, .good):
            return (next, .days(intervalDays(next.stability)))
        case (.learning, _), (.relearning, _):
            let steps = memory.phase == .learning ? learningSteps : relearningSteps
            next.step = rating == .again ? 0 : memory.step + 1
            if next.step < steps.count { return (next, .minutes(steps[next.step])) }
            next.phase = .review
            next.step = 0
            return (next, .days(intervalDays(next.stability)))
        }
    }

    static func intervalDays(_ stability: Double) -> Int {
        let days = stability / factor * (pow(desiredRetention, 1 / decay) - 1)
        return Int(min(max(days.rounded(.toNearestOrEven), 1), maximumInterval))
    }

    private static func clamp(_ difficulty: Double) -> Double { min(max(difficulty, 1), 10) }

    private static func initialDifficulty(_ rating: Int) -> Double {
        w[4] - exp(w[5] * Double(rating - 1)) + 1
    }

    private static func nextDifficulty(_ d: Double, _ rating: Rating) -> Double {
        let delta = -w[6] * Double(rating.rawValue - 3)
        let damped = d + (10 - d) * delta / 9
        return clamp(w[7] * initialDifficulty(4) + (1 - w[7]) * damped)
    }

    private static func shortTermStability(_ s: Double, _ rating: Rating) -> Double {
        let increase = exp(w[17] * (Double(rating.rawValue - 3) + w[18])) * pow(s, -w[19])
        return s * (rating == .good ? max(increase, 1) : increase)
    }

    private static func forgetStability(_ d: Double, _ s: Double, _ r: Double) -> Double {
        let long = w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp((1 - r) * w[14])
        return min(long, s / exp(w[17] * w[18]))
    }

    private static func recallStability(_ d: Double, _ s: Double, _ r: Double) -> Double {
        s * (1 + exp(w[8]) * (11 - d) * pow(s, -w[9]) * (exp((1 - r) * w[10]) - 1))
    }
}
