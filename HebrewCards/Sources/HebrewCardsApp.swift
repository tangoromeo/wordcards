import HebrewCardsKit
import SwiftUI

@main
struct HebrewCardsApp: App {
    private let session: Session?

    init() {
        guard let container = try? Store.container() else {
            session = nil
            return
        }
        let dictionary = Bundle.main.url(forResource: "dictionary", withExtension: "sqlite").flatMap(WordDictionary.init)
        let store = Store(container: container, dictionary: dictionary, textbook: Self.textbook(),
                          lessonsFolder: Store.appFolder?.appending(path: "Lessons"))
        try? store.linkWords()
        session = Session(store: store)
    }

    /// Список слов учебника кладётся в Documents отдельно: в приложение он не входит (ТЗ, раздел 8).
    private static func textbook() -> [String] {
        let url = URL.documentsDirectory.appending(path: "textbook.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                StudyView(session: session)
            } else {
                ContentUnavailableView(
                    "Не удалось открыть базу карточек", systemImage: "exclamationmark.triangle",
                    description: Text("Перезапустите приложение. Удалять его не нужно: вместе с ним пропадут слова."))
            }
        }
        .backgroundTask(.urlSession(Uploader.identifier)) { await session?.importer.drain() }
    }
}
