import HebrewCardsKit
import Observation
import UIKit

/// Копии карточек в iCloud Drive, папка «Карточки». iCloud выключен: приложение работает как раньше.
@MainActor @Observable
final class Cloud {
    /// Новые первыми.
    private(set) var copies: [CloudCopy] = []
    /// nil: ещё не знаем.
    private(set) var isAvailable: Bool?
    @ObservationIgnored private var query: NSMetadataQuery?
    @ObservationIgnored private var isSaving = false

    /// Первый вызов готовит папку и может быть долгим, поэтому не на главном потоке.
    private nonisolated static func folder() async -> URL? {
        await Task.detached {
            FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appending(path: "Documents")
        }.value
    }

    /// Метка установки: пропадает вместе с приложением.
    private static var install: String {
        if let saved = UserDefaults.standard.string(forKey: "install") { return saved }
        let new = String(UUID().uuidString.prefix(6))
        UserDefaults.standard.set(new, forKey: "install")
        return new
    }

    /// Следить за списком копий. Запрос видит и те, что ещё не скачаны на этот телефон.
    func start() async {
        isAvailable = await Self.folder() != nil
        guard isAvailable == true, query == nil else { return }
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE '*.json'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        self.query = query
        query.start()
    }

    private func update() {
        guard let query else { return }
        query.disableUpdates()
        copies = CloudCopy.sorted((0..<query.resultCount).compactMap {
            (query.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemURLKey) as? URL
        })
        query.enableUpdates()
    }

    /// Последняя копия. После установки список приходит из сети не сразу.
    func latest() async -> CloudCopy? {
        await start()
        guard isAvailable == true else { return nil }
        for _ in 0..<60 {
            if let copy = copies.first { return copy }
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    /// Раз в день, когда приложение уходит с экрана.
    func save(_ store: Store) {
        guard !isSaving, (try? store.isUntouched()) == false else { return }
        isSaving = true
        let work = UIApplication.shared.beginBackgroundTask(withName: "Копия в iCloud")
        let install = Self.install
        Task {
            defer {
                isSaving = false
                UIApplication.shared.endBackgroundTask(work)
            }
            guard let folder = await Self.folder(),
                  await Task.detached(operation: { CloudCopy.isNeeded(in: folder, install: install) }).value,
                  let archive = try? store.archive() else { return }
            await Task.detached { try? CloudCopy.save(archive.data(), in: folder, install: install) }.value
        }
    }
}
