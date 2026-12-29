import Foundation
import SQLite3

/// Статья справочника.
public struct Lemma: Identifiable, Sendable {
    public var ref: String
    public var kind: WordKind
    public var plain: String
    public var vocalized: String?
    public var reading: String?
    public var gender: Gender?
    public var en: [String]
    public var ru: String?
    public var isException: Bool?
    public var vowelChange: Bool
    public var rank: Int?
    /// Для фраз: множественное по-русски и прилагательные, которые подходят по смыслу.
    var ruPlural: String?
    var adjectives: [String] = []
    /// Неверное чтение, которое было у слова в прежнем справочнике.
    var wasReading: String?

    public var id: String { ref }

    /// «По вторникам»: так форма дней недели звучит по-русски. У остальных слов подпись общая.
    public var pluralLabel: String? {
        guard let ruPlural, ruPlural.hasPrefix("по ") else { return nil }
        return ruPlural.prefix(1).uppercased() + ruPlural.dropFirst()
    }
}

/// Справочник из `tools/dict-build`, только для чтения.
@MainActor
public final class WordDictionary {
    private nonisolated(unsafe) let db: OpaquePointer
    private static let columns =
        "l.ref, l.kind, l.plain, l.vocalized, l.reading, l.gender, l.en, l.ru, l.is_exception, l.vowel_change, l.rank, l.ru_plural, l.adjectives, l.was_reading"

    public init?(url: URL) {
        var handle: OpaquePointer?
        // immutable: файл в бандле, рядом ничего создавать нельзя.
        let uri = url.absoluteString + "?immutable=1"
        guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            return nil
        }
        db = handle
        guard !frequent(limit: 1).isEmpty else { return nil }
    }

    deinit { sqlite3_close(db) }

    public func lemma(_ ref: String) -> Lemma? {
        lemmas("where l.ref = ?", [ref]).first
    }

    /// Статьи с таким написанием начальной формы, полным (שולחן) или кратким (שלחן).
    public func lemmas(plain: String) -> [Lemma] {
        lemmas("""
            where l.plain = ?1 or l.id in (select lemma_id from form where plain = ?1 and role = 'spelling')
            order by l.rank is null, l.rank
            """, [plain])
    }

    /// Статьи, у которых есть такая форма: נשים → אישה.
    public func lemmas(form plain: String) -> [Lemma] {
        lemmas("where l.id in (select lemma_id from form where plain = ? and role = 'shown') order by l.rank is null, l.rank", [plain])
    }

    /// Поиск по ивриту (и по любой форме), по-русски и по чтению.
    public func search(_ text: String, limit: Int = 30) -> [Lemma] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }
        if Hebrew.hasLetters(query) {
            let plain = Hebrew.plain(query)
            return lemmas("""
                where l.plain = ?1 or l.id in (select lemma_id from form where plain = ?1)
                   or (l.plain >= ?1 and l.plain < ?1 || char(1515))
                order by l.plain != ?1, l.ru is null, l.rank is null, l.rank limit \(limit)
                """, [plain])
        }
        guard query.count > 1 else { return [] }
        let ru = query.replacingOccurrences(of: "ё", with: "е")
        let sound = query.replacingOccurrences(of: "э", with: "е")
        return lemmas("""
            where l.ru is not null and (replace(l.ru, 'ё', 'е') like ?1 || '%' or replace(l.ru, 'ё', 'е') like '% ' || ?1 || '%'
               or replace(replace(l.reading, char(769), ''), 'э', 'е') like ?2 || '%')
            order by not (replace(l.ru, 'ё', 'е') = ?1 or replace(l.ru, 'ё', 'е') like ?1 || ',%' or replace(l.ru, 'ё', 'е') like ?1 || ';%'), l.rank is null, l.rank limit \(limit)
            """, [ru, sound])
    }

    /// Частые слова с переводом. Служебные отдельно не показываются (ТЗ, раздел 4).
    public func frequent(limit: Int) -> [Lemma] {
        lemmas("""
            where l.rank is not null and l.ru is not null and l.pos not in ('prep', 'conj', 'prep_phrase', 'name', 'suffix', 'prefix')
            order by l.rank limit \(limit)
            """, [])
    }

    /// Формы для показа: множественное, четыре формы прилагательного, инфинитив и настоящее время.
    public func forms(_ ref: String) -> [WordForm] {
        rows("select f.tag, f.plain, f.vocalized, f.reading from form f join lemma l on l.id = f.lemma_id where l.ref = ? and f.role = 'shown'", [ref]) {
            WordForm(tag: Self.text($0, 0)!, plain: Self.text($0, 1)!, vocalized: Self.text($0, 2), translit: Self.text($0, 3))
        }
    }

    /// Неверные огласовки, которые были у этой формы в прежнем справочнике.
    func oldVocalized(_ ref: String, _ form: WordForm) -> String? {
        rows("select f.was from form f join lemma l on l.id = f.lemma_id where l.ref = ? and f.role = 'shown' and f.tag = ? and f.plain = ?",
             [ref, form.tag, form.plain]) { Self.text($0, 0) }.first ?? nil
    }

    private func lemmas(_ clause: String, _ values: [String]) -> [Lemma] {
        rows("select \(Self.columns) from lemma l \(clause)", values) { row in
            Lemma(
                ref: Self.text(row, 0)!, kind: Self.text(row, 1).flatMap(WordKind.init) ?? .other, plain: Self.text(row, 2)!,
                vocalized: Self.text(row, 3), reading: Self.text(row, 4),
                gender: Self.text(row, 5).flatMap { $0 == "m" ? .masculine : $0 == "f" ? .feminine : nil },
                en: Self.text(row, 6).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? [],
                ru: Self.text(row, 7), isException: Self.int(row, 8).map { $0 == 1 },
                vowelChange: Self.int(row, 9) == 1, rank: Self.int(row, 10),
                ruPlural: Self.text(row, 11), adjectives: Self.text(row, 12)?.components(separatedBy: ", ") ?? [],
                wasReading: Self.text(row, 13))
        }
    }

    private func rows<T>(_ sql: String, _ values: [String], _ make: (OpaquePointer) -> T) -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            assertionFailure(String(cString: sqlite3_errmsg(db)))
            return []
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() { sqlite3_bind_text(statement, Int32(i + 1), value, -1, transient) }
        var out: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW { out.append(make(statement)) }
        return out
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(row, column).map { String(cString: $0) }
    }

    private static func int(_ row: OpaquePointer, _ column: Int32) -> Int? {
        sqlite3_column_type(row, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(row, column))
    }
}

public enum Plural {
    /// Исключение по окончанию (ТЗ, раздел 6). nil: данных мало.
    public static func isException(gender: Gender?, plural: String) -> Bool? {
        if plural.hasSuffix("יים") { return nil }  // парные: עיניים
        return switch (gender, plural.suffix(2)) {
        case (.masculine, "ות"), (.feminine, "ים"): true
        case (.masculine, "ים"), (.feminine, "ות"): false
        default: nil
        }
    }
}
