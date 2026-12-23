import HebrewCardsKit
import SwiftUI

@main
struct HebrewCardsApp: App {
    private let session: Session?

    init() {
        session = (try? Store.container()).map { Session(store: Store(container: $0)) }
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
    }
}
