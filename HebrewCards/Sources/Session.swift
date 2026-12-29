import Foundation
import HebrewCardsKit
import Observation
import WidgetKit

/// Одно занятие: какая карточка на экране, открыт ли ответ, что можно отменить.
@MainActor @Observable
final class Session {
    let store: Store
    let importer: Importer
    private(set) var card: Card?
    private(set) var undoable: ReviewLog?
    private(set) var isReplacing = false
    /// В уроках остались новые слова: есть что предложить сверх лимита.
    private(set) var hasOwnNewWords = false
    var isRevealed = false
    /// Проверка «Уже знаю» вместо обычной карточки и её итог.
    private(set) var quiz: KnownQuiz?
    private(set) var result: QuizResult?
    /// Вопрос фразой на карточке `phrase`.
    private(set) var phrase: Phrase?
    var error: String?
    /// Приложение только что установлено, а в iCloud есть копия.
    var offered: CloudCopy?
    private var undoReveals = false
    private var checksInRow = 0
    /// Карточка с виджета: держится на экране, пока на неё не ответят.
    private var requested: UUID?
    private var undoTimer: Task<Void, Never>?

    init(store: Store) {
        self.store = store
        importer = Importer(store: store)
        load()
        importer.onApplied = { [weak self] in self?.refresh() }
        // Слово убирают и с других экранов, а карточка под ними остаётся: отпустить её до удаления.
        store.willRemove = { [weak self] word in
            guard let self, card?.word === word else { return }
            card = nil
            quiz = nil
            result = nil
            phrase = nil
        }
        importer.onRestore = { [weak self] archive in Task { await self?.restore(archive) } }
        if (try? store.isUntouched()) == true { Task { await offerCopy() } }
    }

    private func offerCopy() async {
        // Пока список копий шёл из сети, человек мог начать учиться.
        guard let copy = await importer.cloud.latest(), (try? store.isUntouched()) == true else { return }
        offered = copy
    }

    func restore(_ copy: CloudCopy) {
        Task {
            do { await restore(try await Task.detached { try copy.archive() }.value) } catch Archive.Failure.newer {
                error = "Копия сделана в более новой версии приложения"
            } catch { self.error = "Не удалось прочитать копию из iCloud. Попробуйте ещё раз в настройках." }
        }
    }

    /// Заменить карточки содержимым файла.
    private func restore(_ archive: Archive) async {
        undoTimer?.cancel()
        undoable = nil
        importer.notice = nil
        isReplacing = true
        card = nil
        quiz = nil
        result = nil
        phrase = nil
        // Дать экранам со старыми словами закрыться.
        try? await Task.sleep(for: .milliseconds(700))
        let message: String
        do {
            try store.replaceAll(with: archive, safety: Store.appFolder?.appending(path: "Backups"))
            message = "Карточки восстановлены. Слов: \(archive.wordCount)"
        } catch { message = "Не удалось восстановить карточки. Прежние на месте." }
        checksInRow = 0
        Task { await importer.resume() }
        isReplacing = false
        load()
        error = error ?? message
    }

    func load() {
        attempt {
            let opened = try requested.flatMap { try store.card($0) }
            card = try opened ?? store.next(checksInRow: checksInRow, extra: extra)
            if card == nil { hasOwnNewWords = try store.hasOwnNewWords() }
            isRevealed = false
            result = nil
            phrase = try card.flatMap { try store.phrase(for: $0) }
            quiz = try card.flatMap { $0.word?.needsCheck == nil ? try store.quiz(for: $0) : nil }
        }
    }

    /// Тап по виджету: эта карточка с закрытым ответом.
    func open(_ id: UUID) {
        undoTimer?.cancel()
        undoable = nil
        requested = id
        load()
    }

    /// Приложение уходит с экрана: виджету нужны слова после сегодняшних ответов.
    func updateWidget() {
        guard let folder = Store.appFolder, let words = try? store.widgetWords(), (try? words.write(folder)) == true else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Ещё порция сверх дневного лимита. Завтра лимит снова обычный.
    func more() {
        extra.words += 1
        load()
    }

    /// Порция слов из учебника и частотного словаря.
    func moreFromDictionary() {
        attempt { extra.dictionary = try store.nextDictionaryPortion() }
        load()
    }

    /// Хранится вместе с учебным днём, чтобы перезапуск не отнял добавленное, а новый день его сбросил.
    private var extra: Extra {
        get {
            let saved = UserDefaults.standard
            guard saved.object(forKey: "extraDay") as? Date == StudyDay().start(of: .now) else { return Extra() }
            return Extra(words: saved.integer(forKey: "extra"), dictionary: saved.integer(forKey: "extraDictionary"))
        }
        set {
            UserDefaults.standard.set(StudyDay().start(of: .now), forKey: "extraDay")
            UserDefaults.standard.set(newValue.words, forKey: "extra")
            UserDefaults.standard.set(newValue.dictionary, forKey: "extraDictionary")
        }
    }

    /// Пока приложение было в фоне, мог подойти срок. Открытую карточку не меняем.
    func refresh() { if card == nil { load() } }

    /// Возвращение в приложение. Карточка осталась с прошлого сеанса, а у нового своя очередь.
    func resume() {
        let untouched = !isRevealed && result == nil && requested == nil && card?.word?.needsCheck == nil
        if untouched, (try? store.startsSession()) == true { load() } else { refresh() }
    }

    /// Спорное слово проверено (или убрано, если `option` нет).
    func resolve(_ option: WordDraft?) {
        guard let word = card?.word, word.needsCheck != nil else { return }
        undoTimer?.cancel()
        undoable = nil
        attempt {
            if let option { try store.resolve(word, with: option) } else { try store.discard(word) }
            checksInRow += 1
            load()
        }
        // Не сохранилось: слово на месте, а карточку уже отпустили.
        if card == nil { load() }
    }

    func answer(_ rating: Rating) {
        guard let card, isRevealed, quiz == nil else { return }
        finish { try store.answer(card, rating) }
    }

    /// Ответ на проверку, nil: «Не помню». Итог остаётся на экране до «Дальше».
    func pick(_ option: QuizWord?) {
        guard let card, let quiz, result == nil else { return }
        undoTimer?.cancel()
        undoable = nil
        attempt {
            result = try store.answer(card, quiz: quiz, picked: option)
            requested = nil
            checksInRow = 0
        }
    }

    /// Та же проверка с теми же вариантами.
    func undoPick() {
        guard let result else { return }
        attempt {
            _ = try store.undo(result)
            self.result = nil
        }
    }

    func markKnown() {
        guard let card, !isRevealed, card.state.status != .known else { return }
        finish { try store.markKnown(card) }
    }

    /// После словаря карточка могла измениться или исчезнуть вместе со своей оценкой.
    func dictionaryClosed() {
        undoTimer?.cancel()
        undoable = nil
        load()
    }

    private func finish(_ action: () throws -> ReviewLog) {
        attempt {
            let wasRevealed = isRevealed
            undoable = try action()
            requested = nil
            undoReveals = wasRevealed
            checksInRow = 0
            undoTimer?.cancel()
            undoTimer = Task {
                try? await Task.sleep(for: .seconds(Config.undoSeconds))
                if !Task.isCancelled { undoable = nil }
            }
            load()
        }
    }

    func undo() {
        guard let log = undoable else { return }
        undoTimer?.cancel()
        undoable = nil
        attempt {
            card = try store.undo(log)
            quiz = nil
            result = nil
            phrase = try card.flatMap { try store.phrase(for: $0) }
            isRevealed = undoReveals
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { self.error = "Не удалось сохранить. Попробуйте ещё раз." }
    }
}
