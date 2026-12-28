import Foundation

/// Файл с копией карточек в iCloud Drive. Работает с любой папкой: где она лежит, решает приложение.
public struct CloudCopy: Identifiable, Equatable, Sendable {
    static let copiesToKeep = 7
    private static let prefix = "Карточки"

    public let url: URL
    public let date: Date
    /// Какая установка приложения сделала копию.
    let install: String

    public var id: URL { url }

    /// «Карточки 2026-12-28 14-05-09 1F3A9C.json». Ещё не скачанный файл может называться «.Карточки ….json.icloud».
    public init?(_ url: URL) {
        var name = url.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(".icloud".count)) }
        let parts = name.split(separator: " ")
        guard name.hasSuffix(".json"), parts.count == 4, parts[0] == Self.prefix,
              let date = Self.format.date(from: "\(parts[1]) \(parts[2])") else { return nil }
        self.url = url.deletingLastPathComponent().appending(path: name)
        self.date = date
        install = String(parts[3].dropLast(".json".count))
    }

    private static var format: DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return format
    }

    /// Копии в папке, новые первыми.
    public static func all(in folder: URL) -> [CloudCopy] {
        sorted((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
    }

    public static func sorted(_ urls: [URL]) -> [CloudCopy] {
        urls.compactMap(CloudCopy.init).sorted { $0.date > $1.date }
    }

    /// Одна копия за учебный день.
    public static func isNeeded(in folder: URL, install: String, now: Date = .now, day: StudyDay = StudyDay()) -> Bool {
        !all(in: folder).contains { $0.install == install && day.start(of: $0.date) == day.start(of: now) }
    }

    /// Записать копию и убрать лишние. Чужие копии не трогать: после переустановки в них могут быть единственные слова.
    public static func save(_ data: Data, in folder: URL, install: String, now: Date = .now) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(prefix) \(format.string(from: now)) \(install).json")
        try coordinate { NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: $0, byAccessor: $1) } action: {
            try data.write(to: $0, options: .atomic)
        }
        for old in all(in: folder).filter({ $0.install == install }).dropFirst(copiesToKeep) {
            try? coordinate { NSFileCoordinator().coordinate(writingItemAt: old.url, options: .forDeleting, error: $0, byAccessor: $1) } action: {
                try FileManager.default.removeItem(at: $0)
            }
        }
    }

    /// Прочитать копию. Если она ещё в облаке, сначала скачивается, поэтому вызывать не на главном потоке.
    public func archive() throws -> Archive {
        if FileManager.default.isUbiquitousItem(at: url) { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
        var data = Data()
        try Self.coordinate { NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: $0, byAccessor: $1) } action: {
            data = try Data(contentsOf: $0)
        }
        return try Archive(data: data)
    }

    private static func coordinate(_ run: (NSErrorPointer, (URL) -> Void) -> Void, action: @escaping (URL) throws -> Void) throws {
        var refused: NSError?, failure: Error?
        run(&refused) { url in do { try action(url) } catch { failure = error } }
        if let error = refused ?? failure { throw error }
    }
}

extension Store {
    /// Только что установлено: своих слов и ответов нет, словарные не считаются.
    public func isUntouched() throws -> Bool {
        try answers(1).isEmpty && words().allSatisfy(\.source.isDictionary)
    }
}
