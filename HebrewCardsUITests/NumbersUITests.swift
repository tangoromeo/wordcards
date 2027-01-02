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
        for title in ["Сказать число", "Примеры", "Число в буквы"] {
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

    private func tap(_ title: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title)).firstMatch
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
