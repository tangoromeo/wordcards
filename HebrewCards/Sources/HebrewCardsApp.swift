import HebrewCardsKit
import SwiftUI

@main
struct HebrewCardsApp: App {
    private let session: Session?

    init() {
        #if DEBUG
        Self.fillForTests()
        #endif
        // Папка сборки меняется с каждой установкой, поэтому годится как её метка.
        guard let folder = Store.appFolder,
              let container = try? Store.open(folder: folder, build: Bundle.main.bundlePath) else {
            session = nil
            return
        }
        let dictionary = Bundle.main.url(forResource: "dictionary", withExtension: "sqlite").flatMap(WordDictionary.init)
        let store = Store(container: container, dictionary: dictionary, textbook: Self.textbook(),
                          lessonsFolder: Store.appFolder?.appending(path: "Lessons"))
        try? store.dropUnstartedDictionaryWords()
        try? store.linkWords()
        try? store.refresh()
        try? store.recheck()
        try? store.repairAntonyms()
        try? store.addMissingPhrases()
        session = Session(store: store)
    }

    #if DEBUG
    /// Тест экрана передаёт карточки тем же файлом, что и экспорт.
    private static func fillForTests() {
        let values = ProcessInfo.processInfo.environment
        guard values["CARDS_TEST_FOLDER"] != nil, let text = values["CARDS_TEST_ARCHIVE"], let folder = Store.appFolder,
              let container = try? Store.container(folder: folder), let archive = try? Archive(data: Data(text.utf8)) else { return }
        try? Store(container: container, lessonsFolder: folder.appending(path: "Lessons")).replaceAll(with: archive)
    }
    #endif

    /// Список слов учебника кладётся в Documents отдельно: в приложение он не входит (ТЗ, раздел 8).
    private static func textbook() -> [String] {
        let url = URL.documentsDirectory.appending(path: "textbook.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                // На время замены базы экраны убираются целиком: они держат слова, которых уже не будет.
                if session.isReplacing { ProgressView("Восстанавливаю карточки") } else { StudyView(session: session) }
            } else {
                ContentUnavailableView(
                    "Не удалось открыть базу карточек", systemImage: "exclamationmark.triangle",
                    description: Text("Слова остались в телефоне. Не удаляйте приложение: вместе с ним пропадут и они. Поможет следующая сборка."))
            }
        }
        .backgroundTask(.urlSession(Uploader.identifier)) { await session?.importer.drain() }
    }
}
