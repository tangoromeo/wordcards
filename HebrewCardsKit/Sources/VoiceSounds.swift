import Foundation

/// Слова, в которых голос ставит ударение не туда, и их верное звучание. Таблицу собирает `tools/voice/sounds.py`.
public struct VoiceSounds: Sendable {
    private let sounds: [String: String]

    public init(_ table: String) {
        var sounds: [String: String] = [:]
        for line in table.split(separator: "\n") {
            let cells = line.split(separator: "\t").map(String.init)
            if cells.count == 3 { sounds[Self.key(cells[0], cells[1])] = cells[2] }
        }
        self.sounds = sounds
    }

    public init(url: URL?) {
        self.init(url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
    }

    /// Текст для голоса по кускам. Заданное в самом тексте (שְׁמוֹנֶה[ˈʃmo.ne]) важнее таблицы.
    public func pieces(_ text: String, reading: String?) -> [(text: String, sound: String?)] {
        let spoken = Hebrew.spoken(text, reading: reading)
        let words = spoken.split(separator: " "), readings = (reading ?? "").split(separator: " ")
        guard words.count == readings.count else { return Said.spoken(spoken) }
        return Said.spoken(zip(words, readings).map { word, reading in
            guard !word.contains("["), let sound = sounds[Self.key(String(word), String(reading))] else { return String(word) }
            return "\(word)[\(sound)]"
        }.joined(separator: " "))
    }

    /// Чтение различает слова с одним написанием. Модель пишет «хо́деш», справочник «хо́дэш»: это одно и то же.
    private static func key(_ word: String, _ reading: String) -> String {
        // По одному знаку: «е» с ударением для Swift другая буква, чем просто «е».
        var same = String.UnicodeScalarView()
        for scalar in reading.decomposedStringWithCanonicalMapping.unicodeScalars { same.append(scalar == "е" ? "э" : scalar) }
        return "\(word)|\(String(same))".precomposedStringWithCanonicalMapping
    }
}
