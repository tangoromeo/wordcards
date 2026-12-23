import Foundation
import SwiftData

/// Защита базы при обновлении: копия до первого запуска новой сборки и проверка, что всё в ней читается.
extension Store {
    static let copiesToKeep = 3

    /// `build`: любая метка, которая меняется с каждой установкой.
    public static func open(folder: URL, build: String, now: Date = .now) throws -> ModelContainer {
        let copies = folder.appending(path: "Backups"), checked = copies.appending(path: "checked")
        let isNew = (try? String(contentsOf: checked, encoding: .utf8)) != build
        // Не хватило места на копию: это не повод не пускать к карточкам, попробуем в следующий раз.
        let copied = isNew ? (try? copyDatabase(folder, to: copies, build: build, now: now)) != nil : true
        let container = try container(folder: folder)
        if isNew {
            try verify(ModelContext(container))
            if copied {
                try? FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
                try? build.write(to: checked, atomically: true, encoding: .utf8)
            }
            // Старые копии уходят, только когда новая сборка открыла базу без потерь.
            prune(copies, "base-")
        }
        return container
    }

    static func prune(_ folder: URL, _ prefix: String) {
        for old in copies(folder, prefix).dropLast(copiesToKeep) { try? FileManager.default.removeItem(at: old) }
    }

    /// Копии от старых к новым.
    static func copies(_ folder: URL, _ prefix: String = "base-") -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func copyDatabase(_ folder: URL, to copies: URL, build: String, now: Date) throws {
        let files = FileManager.default
        // Файл базы, журнал рядом с ним и папка с вырезками. Базу в этот момент никто не держит.
        let parts = try files.contentsOfDirectory(atPath: folder.path).filter {
            $0.hasPrefix("HebrewCards.store") || $0 == ".HebrewCards_SUPPORT"
        }
        guard parts.contains("HebrewCards.store") else { return }
        // Сборка не смогла открыть базу и запущена снова: второй такой же копии не нужно.
        if let last = Self.copies(copies).last, (try? String(contentsOf: last.appending(path: "build"), encoding: .utf8)) == build { return }
        let draft = copies.appending(path: "draft")
        try? files.removeItem(at: draft)
        try files.createDirectory(at: draft, withIntermediateDirectories: true)
        for part in parts { try files.copyItem(at: folder.appending(path: part), to: draft.appending(path: part)) }
        try build.write(to: draft.appending(path: "build"), atomically: true, encoding: .utf8)
        try files.moveItem(at: draft, to: copies.appending(path: stamp("base", now)))
    }

    static func stamp(_ prefix: String, _ now: Date) -> String {
        "\(prefix)-\(String(format: "%013.0f", now.timeIntervalSince1970 * 1000))"
    }

    /// Нечитаемая карточка молча стала бы новой, поэтому лучше не открывать базу совсем: в файле всё останется.
    static func verify(_ context: ModelContext) throws {
        for card in try context.fetch(FetchDescriptor<Card>()) { try card.check() }
        for log in try context.fetch(FetchDescriptor<ReviewLog>()) { try log.check() }
        for word in try context.fetch(FetchDescriptor<Word>()) { try word.check() }
    }
}
