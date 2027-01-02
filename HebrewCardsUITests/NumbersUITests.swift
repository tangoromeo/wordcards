import XCTest

@MainActor
final class NumbersUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment = ["CARDS_TEST_FOLDER": "ui-\(UUID().uuidString)"]
    }

    private func open(_ arguments: [String] = []) {
        app.launchArguments = arguments
        app.launch()
        shoot("Главный экран")
        tap("Числа")
        // Лист выезжает не сразу.
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 1))
        shoot("Числа")
    }

    /// Самые длинные ответы.
    func testLongAnswers() {
        open(["-numberLevel", "thousands", "-letterLevel", "hundreds"])
        for title in ["Сказать число", "Примеры", "Число в буквы"] {
            tap(title)
            app.buttons.containing(NSPredicate(format: "label CONTAINS 'Вспомни и нажми'")).firstMatch.tap()
            shoot(title)
            XCTAssertTrue(app.buttons["Помню"].isHittable)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testRateAnswers() {
        open()
        for title in ["Сказать число", "Примеры", "Который час", "День недели", "Дата", "Число в буквы"] {
            tap(title)
            for rating in ["Не помню", "Помню"] {
                app.buttons.containing(NSPredicate(format: "label CONTAINS 'Вспомни и нажми'")).firstMatch.tap()
                shoot(title)
                tap(rating)
            }
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testTypeAnswers() {
        open()
        for title in ["Число на слух", "Буквы в число"] {
            tap(title)
            // Числа 777 нет ни на одном из начальных уровней.
            app.textFields.firstMatch.typeText("777")
            shoot(title)
            tap("Проверить")
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'а не 777'")).firstMatch.waitForExistence(timeout: 5))
            shoot(title)
            tap("Дальше")
            XCTAssertTrue(app.buttons["Проверить"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Проверить"].isEnabled, "прошлый ответ не стёрся")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testTypeTime() {
        open(["-clockLevel", "fives"])
        tap("Время на слух")
        let field = app.textFields.firstMatch
        // Минут 59 не бывает: время всегда кратно пяти.
        field.typeText("1259")
        XCTAssertEqual(field.value as? String, "12:59")
        shoot("Время на слух")
        tap("Проверить")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Это ' AND label ENDSWITH ', а не 12:59'")).firstMatch.waitForExistence(timeout: 5))
        shoot("Время на слух")
        tap("Дальше")
        XCTAssertTrue(app.buttons["Проверить"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Проверить"].isEnabled, "прошлый ответ не стёрся")
    }

    /// Самое длинное объяснение: минуты до следующего часа.
    func testClockToNextHour() {
        open(["-clockLevel", "fives"])
        tap("Который час")
        for _ in 0..<30 {
            app.buttons.containing(NSPredicate(format: "label CONTAINS 'Скажи время'")).firstMatch.tap()
            let note = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'до следующего часа. Час в женском роде, минуты'")).firstMatch
            XCTAssertTrue(app.buttons["Помню"].waitForExistence(timeout: 5))
            if note.exists {
                shoot("Который час, до следующего")
                XCTAssertGreaterThan(note.frame.height, 38, "обрезано: \(note.label)")
                return
            }
            tap("Помню")
        }
        XCTFail("за 30 заданий не было времени после половины")
    }

    func testOrdinals() {
        fillItems()
        open(["-itemLevel", "teens"])
        for title in ["Который по счёту", "Вперемешку"] {
            tap(title)
            var hasOrdinal = false, hasNumber = title != "Вперемешку"
            for turn in 0..<30 where turn < 3 || !hasOrdinal || !hasNumber {
                let question = app.buttons.matching(NSPredicate(format: "label CONTAINS ' · '")).firstMatch
                XCTAssertTrue(question.waitForExistence(timeout: 5))
                let isOrdinal = question.label.contains("-й ·") || question.label.contains("-я ·")
                hasOrdinal = hasOrdinal || isOrdinal
                hasNumber = hasNumber || !isOrdinal
                shoot(title)
                question.tap()
                let note = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'род'")).firstMatch
                XCTAssertTrue(note.waitForExistence(timeout: 5))
                XCTAssertEqual(note.label.contains("После десятого"), isOrdinal)
                XCTAssertGreaterThan(note.frame.height, CGFloat((note.label.count - 1) / 45 + 1) * 19, "обрезано: \(note.label)")
                shoot(title)
                XCTAssertTrue(app.buttons["Помню"].isHittable)
                tap(turn.isMultiple(of: 3) ? "Не помню" : "Помню")
            }
            XCTAssertTrue(hasOrdinal && hasNumber)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Слова, которые дают все виды ответа: обычное, исключение и длинный перевод.
    func testItemsToTen() { checkItems("ten") }
    func testItemsToNineteen() { checkItems("teens") }
    func testItemsToNinetyNine() { checkItems("tens") }

    private func checkItems(_ level: String) {
        fillItems()
        open(["-itemLevel", level])
        tap("Число с предметом")
        var hasException = false
        // До исключения доходим обязательно: у него самое длинное объяснение.
        for turn in 0..<20 where turn < 4 || !hasException {
            // «Вспомни и нажми» есть и на карточке под листом, поэтому ищем по вопросу.
            let question = app.buttons.matching(NSPredicate(format: "label CONTAINS ' · '")).firstMatch
            XCTAssertTrue(question.waitForExistence(timeout: 5))
            shoot("Вопрос \(level)")
            question.tap()
            let note = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'род'")).firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: 5))
            shoot("Ответ \(level)")
            // В строку входит не больше 45 знаков, строка 20 пунктов: если высоты меньше, текст обрезан.
            XCTAssertGreaterThan(note.frame.height, CGFloat((note.label.count - 1) / 45 + 1) * 19, "обрезано: \(note.label)")
            hasException = hasException || note.label.hasSuffix("«-от»")
            let rating = turn.isMultiple(of: 3) ? "Не помню" : "Помню"
            XCTAssertTrue(app.buttons[rating].isHittable)
            tap(rating)
        }
        XCTAssertTrue(hasException)
    }

    func testNoItems() {
        open()
        for title in ["Число с предметом", "Который по счёту", "Вперемешку"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertFalse(row.isEnabled)
        }
    }

    private func fillItems() {
        fill([("ספר", "סֵפֶר", "сэ́фэр", "книга", "masculine", "סְפָרִים", "сфари́м"),
              ("שולחן", "שֻׁלְחָן", "шулха́н", "стол", "masculine", "שֻׁלְחָנוֹת", "шулхано́т"),
              ("מנהלת", "מְנַהֶלֶת", "мэнаhэ́лэт", "директор (женщина)", "feminine", "מְנַהֲלוֹת", "мэнаhало́т")])
    }

    private func fill(_ words: [(plain: String, one: String, reading: String, ru: String, gender: String, many: String, manyReading: String)]) {
        let now = Date.now.timeIntervalSinceReferenceDate
        let records: [[String: Any]] = words.map { word in
            let plural = String(String.UnicodeScalarView(word.many.decomposedStringWithCanonicalMapping.unicodeScalars.filter { (0x05D0...0x05EA).contains($0.value) }))
            return [
                "id": UUID().uuidString, "kind": "noun", "plain": word.plain, "vocalized": word.one, "translit": word.reading, "ru": [word.ru],
                "gender": word.gender, "forms": [["tag": "plural", "plain": plural, "vocalized": word.many, "translit": word.manyReading]],
                "source": "course", "lessonDate": now, "verified": "user", "examples": [String](), "createdAt": now,
                "cards": [["id": UUID().uuidString, "type": "recognize", "state": ["status": "new"], "logs": [Any]()] as [String: Any]],
            ]
        }
        let archive: [String: Any] = ["version": 1, "date": now, "removed": [String](), "words": records, "lessons": [Any]()]
        app.launchEnvironment["CARDS_TEST_ARCHIVE"] = String(decoding: try! JSONSerialization.data(withJSONObject: archive), as: UTF8.self)
    }

    private func tap(_ title: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title)).firstMatch
        // Раздел длиннее экрана, нижних строк до прокрутки нет.
        if !button.waitForExistence(timeout: 3) {
            for _ in 0..<3 where !button.exists || !button.isHittable { app.collectionViews.firstMatch.swipeUp() }
            for _ in 0..<4 where !button.exists || !button.isHittable { app.collectionViews.firstMatch.swipeDown() }
        }
        XCTAssertTrue(button.waitForExistence(timeout: 10), "нет кнопки «\(title)»")
        button.tap()
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
