import UIKit
import XCTest

/// Кнопки, после которых слово или фото исчезает. Экран ещё живёт, а данных уже нет: здесь приложение и падало.
@MainActor
final class ButtonsTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    // MARK: Проверка на месте карточки

    func testRejectWordOnCard() {
        launch(words: ["קיר", "ספר"])
        for _ in 0..<2 {
            XCTAssertTrue(app.buttons["Строка с фото"].waitForExistence(timeout: 5), "нет вырезки с фото")
            tap("Не добавлять")
            alive()
        }
        XCTAssertTrue(app.buttons["Не добавлять"].waitForNonExistence(timeout: 5))
    }

    func testRejectWordWithoutCrop() {
        launch(words: ["קיר"], crops: false)
        tap("Не добавлять")
        alive()
    }

    func testChooseOptionOnCard() {
        launch(words: ["קיר"])
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'перевод קיר'")).firstMatch.tap()
        alive()
    }

    // MARK: Экран фото. Под ним на главном экране открыта карточка с тем же словом.

    func testRejectWordInPhoto() {
        launch(words: ["קיר", "ספר"])
        openPhoto()
        for _ in 0..<2 {
            tap("Не добавлять")
            alive()
        }
        leaveDictionary()
    }

    func testSwipeWordAwayInPhoto() {
        launch(words: ["קיר"], checked: false)
        openPhoto()
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'перевод קיר'")).firstMatch.swipeLeft()
        tap("Убрать")
        alive()
        leaveDictionary()
    }

    func testRemoveWholePhoto() {
        launch(words: ["קיר", "ספר"])
        openPhoto()
        let remove = app.buttons["Убрать вместе со словами"]
        for _ in 0..<5 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        app.buttons.matching(identifier: "Убрать вместе со словами").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(app.staticTexts["Фото пока нет"].waitForExistence(timeout: 5))
        alive()
    }

    // MARK: Словарь

    func testDeleteOpenWordInDictionary() {
        launch(words: ["קיר"], checked: false)
        tap("Словарь")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("קיר")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'перевод קיר'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        for title in ["Удалить", "Delete"] where app.buttons[title].exists { app.buttons[title].tap() }
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        alive()
    }

    // MARK: Помощники

    private func tap(_ title: String) {
        let button = app.buttons[title].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "нет кнопки «\(title)»")
        button.tap()
    }

    /// Падение случается не сразу, а при следующей перерисовке.
    private func alive() {
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 2), "приложение упало")
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func openPhoto() {
        tap("Словарь")
        tap("Фото")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Тетрадь'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
    }

    private func leaveDictionary() {
        for _ in 0..<2 { app.navigationBars.buttons.firstMatch.tap() }
        tap("Готово")
        alive()
    }

    private func launch(words: [String], checked: Bool = true, crops: Bool = true) {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 60)).jpegData(withCompressionQuality: 0.8) {
            UIColor.yellow.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 300, height: 60))
        }.base64EncodedString()
        let lesson = UUID().uuidString, now = Date.now.timeIntervalSinceReferenceDate
        let records: [[String: Any]] = words.map { word in
            var record: [String: Any] = [
                "id": UUID().uuidString, "kind": "noun", "plain": word, "vocalized": word, "ru": ["перевод \(word)"], "forms": [Any](),
                "source": "course", "lessonDate": now, "verified": "llm", "examples": [String](), "lesson": lesson, "page": 1, "createdAt": now,
                "cards": [["id": UUID().uuidString, "type": "recognize", "state": ["status": "new"], "logs": [Any]()] as [String: Any]],
            ]
            if crops { record["crop"] = image }
            if checked {
                record["needsCheck"] = ["reason": "Проверьте слово", "options": [
                    ["hebrew": word, "ru": "перевод \(word)", "translit": "", "kind": "noun", "plural": ""]]] as [String: Any]
            }
            return record
        }
        let archive: [String: Any] = [
            "version": 1, "date": now, "removed": [String](), "words": records,
            "lessons": [["id": lesson, "date": now, "createdAt": now, "title": "Тетрадь", "pages": 1, "status": "done", "attempts": 1,
                         "cropped": [String](), "photos": ["1": image]] as [String: Any]],
        ]
        let data = try! JSONSerialization.data(withJSONObject: archive)
        app.launchEnvironment = ["CARDS_TEST_FOLDER": "ui-\(UUID().uuidString)", "CARDS_TEST_ARCHIVE": String(decoding: data, as: UTF8.self)]
        app.launch()
    }
}
