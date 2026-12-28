import Foundation
import SQLite3
import SwiftData
import Testing
@testable import HebrewCardsKit

private final class SafetyBundle {}

/// База переживает обновления: образец сделан сборкой от 2026-12-23. Его не обновлять, для новых форматов добавлять новые образцы.
@MainActor
struct SafetyTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var copies: URL { folder.appending(path: "Backups") }
    let crop = "C752A183-ED2E-4B12-B829-F7CB0B4CE80F"

    /// Положить образец так, как он лежит в телефоне.
    init() throws {
        let bundle = Bundle(for: SafetyBundle.self), files = FileManager.default
        let external = folder.appending(path: ".HebrewCards_SUPPORT/_EXTERNAL_DATA")
        try files.createDirectory(at: external, withIntermediateDirectories: true)
        try files.copyItem(at: #require(bundle.url(forResource: "base-2026-12-23", withExtension: "store")),
                           to: folder.appending(path: "HebrewCards.store"))
        try files.copyItem(at: #require(bundle.url(forResource: crop, withExtension: nil)), to: external.appending(path: crop))
    }

    func store(_ folder: URL, build: String = "1") throws -> Store {
        Store(container: try Store.open(folder: folder, build: build), lessonsFolder: folder.appending(path: "Lessons"))
    }

    func sql(_ text: String, in folder: URL) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open(folder.appending(path: "HebrewCards.store").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        try #require(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK)
    }

    func expectSample(_ store: Store) throws {
        let words = try store.words()
        #expect(Set(words.map(\.plain)) == ["קיר", "ספר", "דלת", "גרוש"])
        let wall = try #require(words.first { $0.plain == "קיר" })
        #expect(wall.ru == ["стена"])
        #expect(wall.plural?.vocalized == "קִירוֹת")
        #expect(wall.antonym == "חַלּוֹן")
        #expect(wall.crop == Data((0..<300_000).map { UInt8($0 % 251) }))
        let card = try #require(wall.card(.recognize))
        #expect(card.state.memory?.phase == .relearning)
        #expect(card.state.memory?.stability == 0.6827348149809292)
        #expect(card.logs.count == 3)
        #expect(words.first { $0.plain == "ספר" }?.card(.recognize)?.state.status == .known)
        let door = try #require(words.first { $0.plain == "דלת" })
        #expect(door.needsCheck?.options.count == 2)
        #expect(words.first { $0.plain == "גרוש" }?.writtenForms == ["גְרוּשָׁה"])
        let lesson = try #require(try store.lessons().first)
        #expect(lesson.words.count == 2)
        #expect(lesson.text == "текст урока")
        #expect(lesson.reply?.items.count == 2)
        #expect(try store.context.fetch(FetchDescriptor<RemovedLemma>()).count == 1)
    }

    @Test func oldDatabaseOpensWithoutLosses() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try expectSample(try store(folder))
    }

    /// Слова, отмеченные «Уже знаю» прежней сборкой, проверяются и отменяются.
    @Test func oldKnownWordIsChecked() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try #require(Bundle(for: SafetyBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        let store = Store(container: try Store.open(folder: folder, build: "1"), dictionary: WordDictionary(url: file))
        let card = try #require(try store.words().first { $0.plain == "ספר" }?.card(.recognize))
        let quiz = try #require(try store.quiz(for: card))
        #expect(quiz.options.count == 4)
        for picked in [quiz.target, quiz.options.first { $0.plain == "קיר" }, nil] {
            _ = try store.undo(try store.answer(card, quiz: quiz, picked: picked))
            try expectSample(store)
        }
        // И на диске, а не только в памяти.
        try expectSample(try self.store(folder))
    }

    /// Поиск слов для фраз при запуске прежние карточки не меняет.
    @Test func oldDatabaseGetsPhrasesWithoutLosses() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try #require(Bundle(for: SafetyBundle.self).url(forResource: "dictionary", withExtension: "sqlite"))
        let store = Store(container: try Store.open(folder: folder, build: "1"), dictionary: WordDictionary(url: file))
        let wall = try #require(try store.words().first { $0.plain == "קיר" })
        try store.addMissingPhrases()
        #expect(wall.card(.phrase) == nil)
        _ = try store.undo(try store.markKnown(wall.card(.recognize)!))
        #expect(wall.card(.phrase) == nil)
        try expectSample(try self.store(folder))
        // Новая карточка переживает экспорт.
        try store.markKnown(wall.card(.recognize)!)
        #expect(try Archive(data: store.archive().data()).words.flatMap(\.cards).contains { $0.type == "phrase" })
    }

    @Test func copyIsMadeOncePerBuildAndIsComplete() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try store(folder, build: "1")
        _ = try store(folder, build: "1")
        let copy = try #require(Store.copies(copies).first)
        #expect(Store.copies(copies).count == 1)
        try expectSample(Store(container: try Store.container(folder: copy)))
        for build in ["2", "3", "4", "5"] { _ = try Store.open(folder: folder, build: build, now: .now + Double(build)! * 10) }
        #expect(Store.copies(copies).count == Store.copiesToKeep)
        #expect(!Store.copies(copies).contains(copy))
    }

    /// Карточка не читается: базу не открывать, ничего не сбрасывать и не плодить копии.
    @Test(arguments: ["update ZCARD set ZSTATEDATA = cast('{\"status\":\"broken\"}' as blob) where Z_PK = 1",
                      "update ZREVIEWLOG set ZPREVIOUSDATA = cast('{}' as blob) where Z_PK = 1",
                      "update ZWORD set ZNEEDSCHECKDATA = cast('{}' as blob) where ZNEEDSCHECKDATA is not null"])
    func unreadableCardStopsOpening(damage: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try sql(damage, in: folder)
        #expect(throws: (any Error).self) { try store(folder) }
        #expect(throws: (any Error).self) { try store(folder) }
        #expect(Store.copies(copies).count == 1)
    }

    @Test func newInstallHasNothingToCopy() throws {
        let empty = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        #expect(try store(empty).words().isEmpty)
        #expect(Store.copies(empty.appending(path: "Backups")).isEmpty)
    }

    // MARK: Экспорт и импорт

    @Test func exportImportWithoutLosses() throws {
        let other = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { for f in [folder, other] { try? FileManager.default.removeItem(at: f) } }
        let first = try store(folder), now = Date.now
        // Снимок, который ещё хранится.
        let lesson = try #require(try first.lessons().first), pages = try #require(first.folder(lesson))
        lesson.pages = 1
        try first.save()
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: pages.appending(path: "1.jpg"))
        let file = try first.archive(now: now).data()

        // В пустую базу.
        let second = try store(other)
        try second.replaceAll(with: Archive(data: file))
        try expectSample(second)
        #expect(second.photo(try #require(try second.lessons().first), page: 1) == Data([1, 2, 3]))
        #expect(try second.archive(now: now).data() == file)

        // Поверх той же базы, после новых ответов, и ещё раз с диска.
        let book = try #require(try first.words().first { $0.plain == "ספר" })
        try first.delete(book)
        try first.replaceAll(with: Archive(data: file), safety: copies, now: now)
        #expect(try first.archive(now: now).data() == file)
        #expect(try Store(container: try Store.container(folder: folder), lessonsFolder: folder.appending(path: "Lessons"))
            .archive(now: now).data() == file)
        let saved = try #require(Store.copies(copies, "before-import-").first)
        #expect(try Archive(data: Data(contentsOf: saved)).wordCount == 3)
    }

    @Test func wrongFileIsRefused() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: Archive.Failure.notArchive) { try Archive(data: Data("[1]".utf8)) }
        #expect(throws: Archive.Failure.notArchive) { try Archive(data: Data(#"{"version":1}"#.utf8)) }
        #expect(throws: Archive.Failure.newer) { try Archive(data: Data(#"{"version":99}"#.utf8)) }
    }

    // MARK: Копии в iCloud

    @Test func cloudKeepsSevenOwnCopiesAndAllOthers() throws {
        let cloud = folder.appending(path: "Cloud"), start = Date(timeIntervalSince1970: 1_800_000_000), day = 86400.0
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try store(folder).archive().data()
        #expect(CloudCopy.isNeeded(in: cloud, install: "OLD111", now: start))
        for i in 0..<3 { try CloudCopy.save(file, in: cloud, install: "OLD111", now: start + Double(i) * day) }
        for i in 3..<13 {
            let now = start + Double(i) * day
            #expect(CloudCopy.isNeeded(in: cloud, install: "NEW222", now: now))
            try CloudCopy.save(file, in: cloud, install: "NEW222", now: now)
            #expect(!CloudCopy.isNeeded(in: cloud, install: "NEW222", now: now + 60))
        }
        try Data("заметка".utf8).write(to: cloud.appending(path: "чужое.json"))
        let copies = CloudCopy.all(in: cloud)
        #expect(copies.count { $0.install == "OLD111" } == 3)
        #expect(copies.filter { $0.install == "NEW222" }.map(\.date) == (6..<13).reversed().map { start + Double($0) * day })
        #expect(try copies[0].archive().wordCount == 4)
    }

    @Test func cloudNamesAreRead() {
        let folder = URL(filePath: "/tmp/x")
        let waiting = CloudCopy(folder.appending(path: ".Карточки 2026-12-28 14-05-09 1F3A9C.json.icloud"))
        #expect(waiting?.url.lastPathComponent == "Карточки 2026-12-28 14-05-09 1F3A9C.json")
        #expect(waiting?.install == "1F3A9C")
        #expect(CloudCopy(folder.appending(path: "Карточки 2026-12-28.json")) == nil)
    }

    /// Копию предлагать, только пока терять нечего.
    @Test func untouchedUntilFirstAnswerOrOwnWord() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try !store(folder).isUntouched())
        let empty = Store(container: try Store.container(inMemory: true))
        #expect(try empty.isUntouched())
        var draft = WordDraft()
        draft.hebrew = "קיר"
        draft.ru = "стена"
        let word = try empty.add(draft)
        #expect(try !empty.isUntouched())
        word.sourceRaw = WordSource.frequency.rawValue
        #expect(try empty.isUntouched())
        try empty.answer(word.card(.recognize)!, .good)
        #expect(try !empty.isUntouched())
    }
}
