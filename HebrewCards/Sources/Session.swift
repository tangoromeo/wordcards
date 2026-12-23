import Foundation
import HebrewCardsKit
import Observation

/// Одно занятие: какая карточка на экране, открыт ли ответ, что можно отменить.
@MainActor @Observable
final class Session {
    let store: Store
    private(set) var card: Card?
    private(set) var undoable: ReviewLog?
    var isRevealed = false
    var error: String?
    private var undoReveals = false
    private var undoTimer: Task<Void, Never>?

    init(store: Store) {
        self.store = store
        load()
    }

    func load() {
        attempt {
            card = try store.next()
            isRevealed = false
        }
    }

    /// Пока приложение было в фоне, мог подойти срок. Открытую карточку не меняем.
    func refresh() { if card == nil { load() } }

    func answer(_ rating: Rating) {
        guard let card, isRevealed else { return }
        finish { try store.answer(card, rating) }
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
            undoReveals = wasRevealed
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
            isRevealed = undoReveals
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { self.error = "Не удалось сохранить. Попробуйте ещё раз." }
    }
}
