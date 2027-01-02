import Foundation
import Testing
@testable import HebrewCardsKit

private func same(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping }

struct ClockTests {
    @Test(arguments: [
        (7, 0, "שֶׁבַע", "шэ́ва"), (7, 15, "שֶׁבַע וָרֶבַע", "шэ́ва варэ́ва"), (7, 30, "שֶׁבַע וָחֵצִי", "шэ́ва вахэ́ци"), (7, 45, "רֶבַע לִשְׁמוֹנֶה", "рэ́ва лишмо́нэ"),
        (7, 5, "שֶׁבַע וַחֲמִשָּׁה", "шэ́ва вахамиша́"), (2, 10, "שְׁתַּיִם וַעֲשָׂרָה", "шта́йим ваасара́"), (7, 20, "שֶׁבַע וְעֶשְׂרִים", "шэ́ва вээсри́м"),
        (4, 25, "אַרְבַּע וְעֶשְׂרִים וַחֲמִשָּׁה", "арба́ вээсри́м вахамиша́"), (7, 35, "עֶשְׂרִים וַחֲמִשָּׁה לִשְׁמוֹנֶה", "эсри́м вахамиша́ лишмо́нэ"),
        (7, 40, "עֶשְׂרִים לִשְׁמוֹנֶה", "эсри́м лишмо́нэ"), (6, 50, "עֲשָׂרָה לְשֶׁבַע", "асара́ лэшэ́ва"), (4, 55, "חֲמִשָּׁה לְחָמֵשׁ", "хамиша́ лэхамэ́ш"),
        (12, 45, "רֶבַע לְאַחַת", "рэ́ва лэаха́т"), (11, 50, "עֲשָׂרָה לִשְׁתֵּים עֶשְׂרֵה", "асара́ лиштэйм эсрэ́"),
    ])
    func says(_ hour: Int, _ minute: Int, _ hebrew: String, _ reading: String) {
        let said = HebrewClock.say(hour, minute)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    /// На слух время должно узнаваться однозначно.
    @Test func everyTimeIsDifferent() {
        let all = (1...12).flatMap { hour in stride(from: 0, to: 60, by: 5).map { HebrewClock.say(hour, $0) } }
        #expect(Set(all.map(\.reading)).count == 144 && Set(all.map { Hebrew.plain($0.hebrew) }).count == 144)
        for said in all { #expect(said.voice.split(separator: " ").count == said.reading.split(separator: " ").count) }
    }

    @Test func text() {
        #expect(HebrewClock.text(705) == "7:05" && HebrewClock.text(700) == "7:00" && HebrewClock.text(1230) == "12:30")
    }

    @Test func notes() {
        #expect(HebrewClock.note(0) == nil)
        #expect(HebrewClock.note(10)!.contains("минуты в мужском"))
        #expect(HebrewClock.note(35)!.hasPrefix("25 минут до следующего часа"))
        #expect(HebrewClock.note(45)!.hasPrefix("Четверть до"))
    }

    @Test(arguments: [("7", "7", 700), ("12", "12", 1200), ("730", "7:30", 730), ("7:305", "73:05", 7305), ("1230", "12:30", 1230), ("12:305", "12:30", 1230), ("705", "7:05", 705)])
    func input(_ typed: String, _ shown: String, _ number: Int) {
        #expect(ClockInput.format(typed) == shown)
        #expect(ClockInput.format(shown) == shown, "Повторное оформление ничего не меняет")
        #expect(ClockInput.number(shown) == number)
    }

    @Test func emptyInput() {
        #expect(ClockInput.number("") == nil && ClockInput.format("") == "" && ClockInput.number(":") == nil)
    }

    /// Стирание с клавиатуры: 7:30 без последней цифры это 73.
    @Test func deleting() { #expect(ClockInput.format("7:3") == "73" && ClockInput.format("12:3") == "1:23") }

    @Test(arguments: ClockLevel.allCases, [NumberExercise.clock, .hearClock])
    func tasksFitLevel(_ level: ClockLevel, _ exercise: NumberExercise) {
        var drill = NumberDrill(exercise, level: .ten, letters: .singles, clockLevel: level)
        var minutes: Set<Int> = [], hours: Set<Int> = []
        for _ in 0..<2000 {
            let task = drill.next()
            minutes.insert(task.number % 100)
            hours.insert(task.number / 100)
            #expect(task.question == HebrewClock.text(task.number) && task.said == HebrewClock.say(task.number / 100, task.number % 100))
        }
        #expect(minutes == Set(stride(from: 0, to: 60, by: level == .quarters ? 15 : 5)))
        #expect(hours == Set(1...12))
    }
}

struct DateTests {
    @Test(arguments: [
        (1, 1, "אֶחָד בְּיָנוּאָר", "эха́д бэя́нуар"), (2, 2, "שְׁנַיִם בְּפֶבְּרוּאָר", "шна́йим бэфэ́бруар"), (5, 3, "חֲמִשָּׁה בְּמֶרְץ", "хамиша́ бэмэ́рц"),
        (12, 4, "שְׁנֵים עָשָׂר בְּאַפְּרִיל", "шнэйм аса́р бэапри́л"), (21, 5, "עֶשְׂרִים וְאֶחָד בְּמַאי", "эсри́м вээха́д бэма́й"),
        (31, 12, "שְׁלוֹשִׁים וְאֶחָד בְּדֵצֶמְבֶּר", "шлоши́м вээха́д бэдэцэ́мбэр"),
    ])
    func says(_ day: Int, _ month: Int, _ hebrew: String, _ reading: String) {
        let said = HebrewDate.say(day, month)
        #expect(same(said.hebrew, hebrew), "\(said.hebrew)")
        #expect(same(said.reading, reading), "\(said.reading)")
    }

    @Test func dateTasks() {
        var drill = NumberDrill(.date, level: .ten, letters: .singles)
        var questions: Set<String> = []
        for _ in 0..<20000 { questions.insert(drill.next().question) }
        #expect(questions.count == 366)
        #expect(questions.contains("29 февраля") && !questions.contains("30 февраля") && !questions.contains("31 апреля") && questions.contains("31 августа"))
    }

    /// Дней всего семь: ошибки подряд не должны остановить упражнение.
    @Test func weekdayTasks() {
        var drill = NumberDrill(.weekday, level: .ten, letters: .singles)
        var seen: [String: String] = [:], last: NumberTask?
        for turn in 0..<500 {
            let task = drill.next()
            #expect(task != last)
            seen[task.question] = Hebrew.plain(task.said.hebrew)
            if turn < 250 { drill.miss(task) }
            last = task
        }
        #expect(seen == ["воскресенье": "יום ראשון", "понедельник": "יום שני", "вторник": "יום שלישי", "среда": "יום רביעי", "четверг": "יום חמישי",
                         "пятница": "יום ששי", "суббота": "שבת"])
    }
}
