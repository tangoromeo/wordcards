import Foundation
import SwiftData

/// Все данные одним файлом JSON. Ключ OpenRouter сюда не входит.
public struct Archive: Codable, Sendable {
    static let currentVersion = 1

    var version = Archive.currentVersion
    var date: Date
    var words: [WordRecord]
    var lessons: [LessonRecord]
    var removed: [String]

    public var wordCount: Int { words.count }

    struct WordRecord: Codable, Sendable {
        var id: UUID
        var kind, plain: String
        var vocalized, translit: String?
        var ru: [String]
        var ruPlural, gender: String?
        var forms: [WordForm]
        var isException: Bool?
        var source: String
        var lessonDate: Date
        var needsCheck: NeedsCheck?
        var verified: String
        var examples: [String]
        var crop: Data?
        var lemmaRef: String?
        var rank: Int?
        var antonym: String?
        var writtenForms: [String]?
        var lesson: UUID?
        var page: Int?
        var createdAt: Date
        var cards: [CardRecord]
    }

    struct CardRecord: Codable, Sendable {
        var id: UUID
        var type: String
        var state: CardState
        var logs: [LogRecord]
    }

    struct LogRecord: Codable, Sendable {
        var id: UUID
        var date: Date
        var type: String
        var rating: Int
        var previous: CardState
    }

    struct LessonRecord: Codable, Sendable {
        var id: UUID
        var date, createdAt: Date
        var title: String
        var pages: Int
        var text: String?
        var status: String
        var failure: String?
        var attempts: Int
        /// Ответ модели как есть, чтобы не потерять и то, чего эта версия не знает.
        var reply: Data?
        var cropped: [UUID]
        /// Снимки, которые ещё хранятся: номер страницы и файл.
        var photos: [Int: Data]
    }

    public enum Failure: Error { case notArchive, newer }

    public init(data: Data) throws {
        struct Header: Decodable { var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw Failure.notArchive }
        guard header.version <= Self.currentVersion else { throw Failure.newer }
        do { self = try JSONDecoder().decode(Archive.self, from: data) } catch { throw Failure.notArchive }
        let ids = words.map(\.id), cards = words.flatMap(\.cards)
        guard Set(ids).count == ids.count, Set(cards.map(\.id)).count == cards.count,
              Set(lessons.map(\.id)).count == lessons.count else { throw Failure.notArchive }
    }

    init(date: Date, words: [WordRecord], lessons: [LessonRecord], removed: [String]) {
        self.date = date
        self.words = words
        self.lessons = lessons
        self.removed = removed
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

extension Store {
    public func archive(now: Date = .now) throws -> Archive {
        // Нечитаемое не выгружать как пустое.
        try Self.verify(context)
        return Archive(
            date: now,
            words: try context.fetch(FetchDescriptor<Word>(sortBy: [SortDescriptor(\.createdAt)])).map(\.record),
            lessons: try context.fetch(FetchDescriptor<Lesson>(sortBy: [SortDescriptor(\.createdAt)])).map { lesson in
                var record = lesson.record
                for page in 0..<max(0, lesson.pages) { record.photos[page + 1] = photo(lesson, page: page + 1) }
                return record
            },
            removed: try context.fetch(FetchDescriptor<RemovedLemma>()).map(\.ref).sorted())
    }

    /// Заменить всё содержимым файла. То, что было, сначала сохраняется в `safety`.
    public func replaceAll(with archive: Archive, safety: URL? = nil, now: Date = .now) throws {
        let old = try self.archive(now: now)
        if let safety {
            try FileManager.default.createDirectory(at: safety, withIntermediateDirectories: true)
            try old.data().write(to: safety.appending(path: Self.stamp("before-import", now) + ".json"), options: .atomic)
        }
        do { try write(archive) } catch {
            context.rollback()
            try write(old)
            throw error
        }
        if let safety { Self.prune(safety, "before-import-") }
    }

    private func write(_ archive: Archive) throws {
        for word in try context.fetch(FetchDescriptor<Word>()) { context.delete(word) }
        for lesson in try context.fetch(FetchDescriptor<Lesson>()) {
            if let folder = folder(lesson) { try? FileManager.default.removeItem(at: folder) }
            context.delete(lesson)
        }
        for lemma in try context.fetch(FetchDescriptor<RemovedLemma>()) { context.delete(lemma) }
        // Отдельно от вставки: иначе запись с тем же id сливается с удаляемой.
        try save()

        var lessons: [UUID: Lesson] = [:]
        for record in archive.lessons {
            let lesson = Lesson(record)
            context.insert(lesson)
            lessons[record.id] = lesson
        }
        for record in archive.words {
            let word = Word(record)
            context.insert(word)
            word.lesson = record.lesson.flatMap { lessons[$0] }
            for item in record.cards {
                let card = Card(item, word: word)
                context.insert(card)
                for log in item.logs { context.insert(ReviewLog(log, card: card)) }
            }
        }
        for ref in Set(archive.removed) { context.insert(RemovedLemma(ref: ref)) }
        try save()
        for record in archive.lessons {
            guard let lesson = lessons[record.id], let folder = folder(lesson), !record.photos.isEmpty else { continue }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (page, data) in record.photos { try data.write(to: folder.appending(path: "\(page).jpg"), options: .atomic) }
        }
    }
}
