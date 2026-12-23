import Foundation

/// Все числа разделов 4 и 5 ТЗ. Стартовые, проверяются на практике.
public enum Config {
    public static let appGroup = "group.com.tyrex.hebrewcards"

    public static let newWordsPerDay = 6
    public static let cardsPerDay = 40

    /// Пороги стабильности карточки `recognize`, дни.
    public static let recallAppears = 21.0
    public static let nikudHides = 30.0

    /// Учебный день начинается в 4:00, чтобы занятие после полуночи не съело завтрашний лимит.
    public static let dayStartHour = 4

    /// Когда больше показывать нечего, карточку с коротким шагом можно показать раньше срока.
    public static let learnAhead: TimeInterval = 20 * 60

    public static let undoSeconds = 5.0
}
