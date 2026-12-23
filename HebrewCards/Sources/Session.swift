import Foundation
import HebrewCardsKit
import Observation

/// Одно занятие: какая карточка на экране, открыт ли ответ, что можно отменить.
@MainActor @Observable
final class Session {
    let store: Store
    private(set) var card: Card?
    private(set) var hasWords = false
    private(set) var undoable: ReviewLog?
    var isRevealed = false
    var error: String?
    private var undoTimer: Task<Void, Never>?

    init(store: Store) {
        self.store = store
        load()
    }

    func load() {
        attempt {
            hasWords = try store.hasWords()
            card = try store.next()
            isRevealed = false
        }
    }

    /// Пока приложение было в фоне, мог подойти срок. Открытую карточку не меняем.
    func refresh() { if card == nil { load() } }

    func answer(_ rating: Rating) {
        guard let card, isRevealed else { return }
        attempt {
            let log = try store.answer(card, rating)
            undoable = log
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
            isRevealed = true
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { self.error = "Не удалось сохранить. Попробуйте ещё раз." }
    }
}
