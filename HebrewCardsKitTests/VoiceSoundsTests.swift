import Foundation
import Testing
@testable import HebrewCardsKit

private final class VoiceBundle {}

@MainActor
struct VoiceSoundsTests {
    private func url(_ name: String, _ type: String) throws -> URL {
        try #require(Bundle(for: VoiceBundle.self).url(forResource: name, withExtension: type))
    }

    private func sounds() throws -> VoiceSounds { VoiceSounds(url: try url("sounds", "tsv")) }

    /// Чтение по огласовкам и ударению: номер ударной гласной и сколько их всего.
    private func stress(_ text: String, vowels: Set<Character>, mark: Character) -> (at: Int?, count: Int) {
        var count = 0, at: Int?
        let marks = text.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "й", with: "")
            .decomposedStringWithCanonicalMapping.unicodeScalars.map(Character.init)
        for ch in marks {
            if ch == mark { at = mark == "ˈ" ? count : count - 1 }
            if vowels.contains(ch) { count += 1 }
        }
        return (at, count)
    }

    @Test func tableAgreesWithReading() throws {
        let lines = try String(contentsOf: url("sounds", "tsv"), encoding: .utf8).split(separator: "\n")
        #expect(lines.count > 200)
        for line in lines {
            let cells = line.split(separator: "\t").map(String.init)
            try #require(cells.count == 3, "\(line)")
            let reading = stress(cells[1], vowels: Set("аэиоуеяюё"), mark: "\u{301}")
            let sound = stress(cells[2], vowels: Set("aeiou"), mark: "ˈ")
            #expect(reading.at != nil && reading == sound, "\(line)")
            #expect(cells[2].filter { $0 == "ˈ" }.count == 1, "\(line)")
            // Эти знаки голос глотает: «г» пишется g, «ц» с дугой.
            #expect(!cells[2].contains("ɡ") && !cells[2].contains("ts") && !cells[2].contains("ʦ"), "\(line)")
        }
    }

    @Test(arguments: ["ספר", "חודש", "איפה", "בוקר", "מים", "עיניים"])
    func dictionaryWordsAreCorrected(_ plain: String) throws {
        let dictionary = try #require(WordDictionary(url: url("dictionary", "sqlite")))
        let sounds = try sounds()
        let words = dictionary.lemmas(plain: plain).filter { $0.ru != nil }.map { ($0.vocalized, $0.reading) }
            + dictionary.lemmas(form: plain).flatMap { dictionary.forms($0.ref) }.filter { $0.plain == plain }.map { ($0.vocalized, $0.translit) }
        #expect(words.contains { sounds.pieces($0.0 ?? "", reading: $0.1).contains { $0.sound != nil } })
    }

    @Test func sameSpellingDiffersByReading() throws {
        let table = VoiceSounds("סֵפֶר\tсэ́фэр\tˈse.feʁ\n")
        #expect(table.pieces("סֵפֶר", reading: "сэ́фэр").map(\.sound) == ["ˈse.feʁ"])
        #expect(table.pieces("סֵפֶר", reading: "се́фер").map(\.sound) == ["ˈse.feʁ"], "Модель пишет «е», справочник «э»")
        #expect(table.pieces("סֵפֶר", reading: "сэфэ́р").map(\.sound) == [nil])
        #expect(table.pieces("סֵפֶר", reading: nil).map(\.sound) == [nil])
        #expect(table.pieces("סַפָּר", reading: "сапа́р").map(\.sound) == [nil])
    }

    @Test func wordsInPhrase() throws {
        let table = VoiceSounds("סֵפֶר\tсэ́фэр\tˈse.feʁ\n")
        let phrase = table.pieces("סֵפֶר גָּדוֹל", reading: "сэ́фэр гадо́л")
        #expect(phrase.map(\.sound) == ["ˈse.feʁ", nil, nil])
        #expect(phrase.map(\.text).joined().precomposedStringWithCanonicalMapping == "סֵפֶר גָּדוֹל".precomposedStringWithCanonicalMapping)
        #expect(table.pieces("סֵפֶר גָּדוֹל", reading: "сэ́фэр").allSatisfy { $0.sound == nil }, "Слова с чтением не сошлись: читать как есть")
    }

    @Test func ownSoundWins() throws {
        let table = VoiceSounds("שְׁמוֹנֶה\tшмо́нэ\tx\n")
        #expect(table.pieces(HebrewNumber.feminine(8).voice, reading: HebrewNumber.feminine(8).reading).map(\.sound) == ["ˈʃmo.ne"])
    }

    /// Слово, где голосу вместо краткого камаца пишется וֹ: в таблице оно лежит уже таким.
    @Test func wordsWithO() throws {
        #expect(try sounds().pieces("מׇחֳרָתַיִם", reading: "мохората́йим").first?.sound?.contains("ˈta") == true)
    }

    @Test func missingTableIsHarmless() {
        #expect(VoiceSounds(url: nil).pieces("סֵפֶר", reading: "сэ́фэр").map(\.text) == ["סֵפֶר".precomposedStringWithCanonicalMapping])
    }
}
