import Foundation

/// Все числа разделов 4 и 5 ТЗ. Стартовые, проверяются на практике.
public enum Config {
    public static let appGroup = "group.com.tyrex.hebrewcards"

    public static let newWordsPerDay = 6
    public static let cardsPerDay = 40
    /// Сколько слов из учебника и частотного словаря приложение добавляет само, в пределах новых за день.
    public static let dictionaryWordsPerDay = 2

    /// Пороги стабильности карточки `recognize`, дни.
    public static let phraseAppears = 7.0
    public static let recallAppears = 7.0
    public static let nikudHides = 30.0

    /// Из скольких обычных слов одно получает вопрос фразой. Исключения получают его все.
    public static let ordinaryPerPhrase = 10

    /// Лестница «Уже знаю», дни. К сроку добавляется случайное отклонение.
    public static let knownLadder = [10, 45, 180, 365]
    public static let knownSpread = 0.9...1.1

    /// Проверка «Уже знаю»: сколько неправильных вариантов и насколько они могут отличаться от слова.
    public static let wrongOptions = 3
    public static let similarDistance = 2.0

    /// Учебный день начинается в 4:00, чтобы занятие после полуночи не съело завтрашний лимит.
    public static let dayStartHour = 4

    /// Когда больше показывать нечего, карточку с ответом «Не помню» можно показать раньше срока.
    public static let learnAhead: TimeInterval = 20 * 60

    /// Пауза между ответами, после которой начинается новый сеанс.
    public static let sessionPause: TimeInterval = 5 * 60

    /// Сколько спорных слов можно спросить подряд.
    public static let checksInRow = 2

    public static let undoSeconds = 5.0

    /// Виджет: сколько слов чередовать и на сколько часов вперёд расписание.
    public static let widgetWords = 8
    public static let widgetHours = 24
}
