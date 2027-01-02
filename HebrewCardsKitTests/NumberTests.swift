import Foundation
import Testing
@testable import HebrewCardsKit

private let book = Countable(ru: "книга", gender: .masculine, one: Said("סֵפֶר", "сэ́фэр"), many: Said("סְפָרִים", "сфари́м"))

struct NumberTests {
    @Test(arguments: [
        (0, "אֶפֶס", "э́фэс"), (8, "שְׁמוֹנֶה", "шмо́нэ"), (12, "שְׁתֵּים עֶשְׂרֵה", "штэйм эсрэ́"), (20, "עֶשְׂרִים", "эсри́м"),
        (21, "עֶשְׂרִים וְאַחַת", "эсри́м вэаха́т"), (32, "שְׁלוֹשִׁים וּשְׁתַּיִם", "шлоши́м ушта́йим"), (49, "אַרְבָּעִים וְתֵשַׁע", "арбаи́м вэтэ́ша"),
        (100, "מֵאָה", "мэа́"), (115, "מֵאָה וַחֲמֵשׁ עֶשְׂרֵה", "мэа́ вахамэ́ш эсрэ́"), (119, "מֵאָה וּתְשַׁע עֶשְׂרֵה", "мэа́ утша эсрэ́"),
        (125, "מֵאָה עֶשְׂרִים וְחָמֵשׁ", "мэа́ эсри́м вэхамэ́ш"), (250, "מָאתַיִם וַחֲמִשִּׁים", "мата́йим вахамиши́м"), (990, "תְּשַׁע מֵאוֹת וְתִשְׁעִים", "тша мэо́т вэтиши́м"),
        (1200, "אֶלֶף וּמָאתַיִם", "э́лэф умата́йим"), (2027, "אַלְפַּיִם עֶשְׂרִים וְשֶׁבַע", "алпа́йим эсри́м вэшэ́ва"),
        (3458, "שְׁלוֹשֶׁת אֲלָפִים אַרְבַּע מֵאוֹת חֲמִשִּׁים וּשְׁמוֹנֶה", "шло́шэт алафи́м арба́ мэо́т хамиши́м ушмо́нэ"),
    ])
    func saysNumber(_ number: Int, _ hebrew: String, _ reading: String) {
        let said = HebrewNumber.feminine(number)
        #expect(said.hebrew.precomposedStringWithCanonicalMapping == hebrew.precomposedStringWithCanonicalMapping)
        #expect(said.reading.precomposedStringWithCanonicalMapping == reading.precomposedStringWithCanonicalMapping)
    }

    @Test func everyNumberIsDifferent() {
        let all = (0...9999).map { HebrewNumber.feminine($0) }
        #expect(Set(all.map { Hebrew.plain($0.hebrew) }).count == 10000)
        #expect(Set(all.map(\.reading)).count == 10000)
    }

    @Test(arguments: [(1, "א׳"), (7, "ז׳"), (10, "י׳"), (14, "י״ד"), (15, "ט״ו"), (16, "ט״ז"), (17, "י״ז"), (23, "כ״ג"), (100, "ק׳"),
                      (115, "קט״ו"), (500, "ת״ק"), (787, "תשפ״ז")])
    func writesLetters(_ number: Int, _ text: String) { #expect(LetterNumber.text(number) == text) }

    @Test func lettersAddUp() {
        for number in 1...799 { #expect(LetterNumber.parts(number).reduce(0, +) == number) }
        #expect(LetterNumber.singles.count == 22)
        #expect(Set((1...799).map(LetterNumber.text)).count == 799)
    }

    @Test(arguments: NumberLevel.allCases)
    func sumsAreRight(_ level: NumberLevel) throws {
        var drill = NumberDrill(.sums, level: level, letters: .singles)
        var signs: Set<String> = []
        for _ in 0..<2000 {
            let task = drill.next()
            let parts = task.question.split(separator: " ").map(String.init)
            let a = try #require(Int(parts[0])), b = try #require(Int(parts[2]))
            let result = switch parts[1] {
            case "+": a + b
            case "−": a - b
            case "×": a * b
            default: a % b == 0 ? a / b : -1
            }
            #expect(task.number == result && a > 0 && b > 0 && result > 0)
            #expect(task.said.hebrew.hasSuffix(HebrewNumber.feminine(result).hebrew))
            signs.insert(parts[1])
        }
        #expect(signs.count == 4)
    }

    @Test func voiceSaysShteym() {
        #expect(HebrewNumber.feminine(112).voice.contains("שְׁתֵּיְם עֶשְׂרֵה"))
        #expect(!HebrewNumber.feminine(112).hebrew.contains("שְׁתֵּיְם"))
    }

    /// 8 и 9 голос читает с ударением на конце, поэтому им задано звучание. На экране его нет.
    @Test func voiceStress() {
        #expect(HebrewNumber.feminine(8).voice.hasSuffix("[ˈʃmo.ne]"))
        #expect(HebrewNumber.feminine(28).voice.hasSuffix("[u.ˈʃmo.ne]"))
        #expect(HebrewNumber.feminine(29).voice.hasSuffix("[ve.ˈte.ʃa]"))
        #expect(HebrewNumber.to(HebrewNumber.feminine(8)).voice.hasSuffix("[li.ˈʃmo.ne]"))
        #expect(HebrewNumber.to(HebrewNumber.feminine(9)).voice.hasSuffix("[le.ˈte.ʃa]"))
        #expect(HebrewNumber.to(HebrewNumber.feminine(28)).voice.hasSuffix("[u.ˈʃmo.ne]"), "Приставка только к первому слову")
        #expect(!HebrewNumber.feminine(18).voice.contains("["), "В 18 ударение и так верное")
        for number in 0...9999 { #expect(!HebrewNumber.feminine(number).hebrew.contains("[")) }
    }

    /// Знак ɡ (U+0261) и «ts» без дуги голос глотает.
    @Test func voiceKnowsSymbols() {
        for number in LetterNumber.singles {
            let voice = LetterNumber.names(number).voice
            #expect(!voice.contains("ɡ") && !voice.contains("ts"))
        }
    }

    @Test func voicePieces() {
        let said = LetterNumber.names(31)
        #expect(!said.hebrew.contains("["))
        let pieces = Said.spoken(Hebrew.spoken(said.voice, reading: said.reading))
        #expect(pieces.map(\.sound) == ["ˈla.med", nil, nil, "ˈa.lef"])
        #expect(pieces.map(\.text).joined().precomposedStringWithCanonicalMapping == said.hebrew.precomposedStringWithCanonicalMapping)
        for number in 0...9999 {
            let said = HebrewNumber.feminine(number)
            let text = Said.spoken(Hebrew.spoken(said.voice, reading: said.reading)).map(\.text).joined()
            #expect(!text.contains("[") && !text.contains("]"))
        }
        #expect(Said.spoken("שָׁלוֹם").map(\.sound) == [nil])
    }

    @Test func dividesByTwo() {
        #expect(HebrewNumber.to(HebrewNumber.feminine(2)).reading.precomposedStringWithCanonicalMapping == "лишта́йим".precomposedStringWithCanonicalMapping)
        #expect(HebrewNumber.to(HebrewNumber.feminine(10)).reading.precomposedStringWithCanonicalMapping == "лээ́сэр".precomposedStringWithCanonicalMapping)
    }

    @Test(arguments: NumberLevel.allCases)
    func numbersFitLevel(_ level: NumberLevel) {
        var drill = NumberDrill(.say, level: level, letters: .singles)
        let range = switch level {
        case .ten: 0...10
        case .teens: 11...19
        case .tens: 20...99
        case .hundreds: 100...999
        case .thousands: 1000...9999
        }
        for _ in 0..<500 { #expect(range.contains(drill.next().number)) }
    }

    @Test(arguments: NumberExercise.allCases)
    func missedTaskComesBack(_ exercise: NumberExercise) {
        for _ in 0..<50 {
            var drill = NumberDrill(exercise, level: .ten, letters: .singles, items: Array(repeating: book, count: 3))
            let missed = drill.next()
            drill.miss(missed)
            let after = (0...NumberDrill.repeatAfter).map { _ in drill.next() }
            #expect(after.firstIndex(of: missed) == NumberDrill.repeatAfter)
        }
    }

    @Test func fifteenIsExplained() {
        var drill = NumberDrill(.writeLetters, level: .ten, letters: .tens)
        let task = (0..<2000).lazy.map { _ in drill.next() }.first { $0.number == 15 }
        #expect(task?.note == "9 + 6, а не 10 + 5")
    }
}
