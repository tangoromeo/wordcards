import Foundation

/// Учебный день: от 4:00 до 4:00 по местному времени.
public struct StudyDay: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    public func start(of date: Date) -> Date {
        let midnight = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .hour, value: Config.dayStartHour, to: midnight)!
        return date >= start ? start : calendar.date(byAdding: .day, value: -1, to: start)!
    }

    public func start(of date: Date, plusDays days: Int) -> Date {
        calendar.date(byAdding: .day, value: days, to: start(of: date))!
    }

    /// Сколько учебных дней прошло. Вечер и следующее утро это один день, а не ноль.
    public func days(from: Date, to: Date) -> Int {
        let a = calendar.startOfDay(for: start(of: from)), b = calendar.startOfDay(for: start(of: to))
        return calendar.dateComponents([.day], from: a, to: b).day!
    }
}
