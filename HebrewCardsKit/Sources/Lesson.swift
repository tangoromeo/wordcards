import Foundation
import SwiftData

public enum LessonStatus: String, Sendable { case sending, done, failed }

/// Снимки одной страницы урока (или вставленный текст) и всё, что из них прочитано.
@Model
public final class Lesson {
    @Attribute(.unique) public var id: UUID
    public var date: Date
    public var createdAt: Date
    public var title: String
    public var pages: Int
    /// Вставленный текст, если урок без фото.
    public var text: String?
    private var statusRaw: String
    private var failureRaw: String?
    public var attempts: Int
    /// Проверенный ответ модели целиком: из него берутся фразы преподавателя.
    private var replyData: Data?
    /// Слова, которые уже были и получили вырезку из этого урока.
    var cropped: [UUID]
    @Relationship(deleteRule: .nullify, inverse: \Word.lesson) public var words: [Word] = []

    init(date: Date, pages: Int, text: String?, now: Date) {
        id = UUID()
        self.date = date
        createdAt = now
        title = ""
        self.pages = pages
        self.text = text
        statusRaw = LessonStatus.sending.rawValue
        attempts = 0
        cropped = []
    }

    public var status: LessonStatus {
        get { LessonStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }

    public var failure: LessonFailure? {
        get { failureRaw.flatMap(LessonFailure.init) }
        set { failureRaw = newValue?.rawValue }
    }

    public var reply: LessonReply? {
        get { replyData.flatMap { try? JSONDecoder().decode(LessonReply.self, from: $0) } }
        set { replyData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    convenience init(_ r: Archive.LessonRecord) {
        self.init(date: r.date, pages: r.pages, text: r.text, now: r.createdAt)
        id = r.id
        title = r.title
        statusRaw = r.status
        failureRaw = r.failure
        attempts = r.attempts
        replyData = r.reply
        cropped = r.cropped
    }

    /// Без снимков: они лежат файлами, их добавляет `Store.archive`.
    var record: Archive.LessonRecord {
        Archive.LessonRecord(
            id: id, date: date, createdAt: createdAt, title: title, pages: pages, text: text, status: statusRaw,
            failure: failureRaw, attempts: attempts, reply: replyData, cropped: cropped, photos: [:])
    }

    public var waiting: [Word] { words.filter { $0.needsCheck != nil }.sorted { $0.createdAt < $1.createdAt } }
    public var ready: [Word] { words.filter { $0.needsCheck == nil }.sorted { $0.createdAt < $1.createdAt } }
}

public enum LessonFailure: String, Error, Sendable {
    case noKey, badKey, noMoney, noModel, busy, empty, unreadable, network, silent, other

    /// Чинится в настройках, а не повтором.
    public var needsSettings: Bool { self == .noKey || self == .badKey || self == .noModel }

    public var text: String {
        switch self {
        case .noKey: "Не задан API-ключ"
        case .badKey: "Ключ отклонён провайдером"
        case .noMoney: "На счёте OpenRouter не хватает денег"
        case .noModel: "Эта модель недоступна для вашего ключа"
        case .busy: "Сервис перегружен, попробуйте позже"
        case .empty: "Не нашёл слов"
        case .unreadable: "Не удалось разобрать страницу"
        case .network: "Не удалось отправить фото"
        case .silent: "Сервис не ответил"
        case .other: "Сервис ответил ошибкой"
        }
    }
}
