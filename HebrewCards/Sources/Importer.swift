import Foundation
import HebrewCardsKit
import Network
import Observation

/// Путь урока от снимка до очереди. Человеку после снимка делать нечего.
@MainActor @Observable
final class Importer {
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var lesson: UUID?
        var failure: LessonFailure?
    }

    let store: Store
    var notice: Notice?
    /// Сколько уроков сейчас разбирается.
    private(set) var active = 0
    @ObservationIgnored var onApplied: () -> Void = {}
    @ObservationIgnored var onRestore: (Archive) -> Void = { _ in }
    @ObservationIgnored private let uploader = Uploader()
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var isOnline = true

    static var model: LessonModel {
        get { UserDefaults.standard.string(forKey: "model").flatMap(LessonModel.init) ?? .opus }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "model") }
    }

    init(store: Store) {
        self.store = store
        uploader.onFinish = { [weak self] in self?.finished($0, $1, $2) }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            MainActor.assumeIsolated { self?.isOnline = online }
        }
        monitor.start(queue: .main)
        Task { await resume() }
    }

    func add(photos: [Data]) async {
        // Уменьшение снимков не должно подвешивать карточку.
        let pages = await Task.detached { photos.compactMap(LessonPage.init(photo:)) }.value
        guard !pages.isEmpty else {
            notice = Notice(text: "Не удалось прочитать фото")
            return
        }
        create(pages: pages, text: nil)
    }

    func add(text: String) { create(pages: [], text: text) }

    private func create(pages: [LessonPage], text: String?) {
        do { try send(store.createLesson(pages: pages, text: text), pages: pages) } catch {
            notice = Notice(text: "Не удалось сохранить фото")
        }
    }

    func retry(_ lesson: Lesson) {
        lesson.attempts = 0
        let pages = (1...max(1, lesson.pages)).compactMap { store.photo(lesson, page: $0) }.compactMap(LessonPage.init(photo:))
        do { try send(lesson, pages: pages) } catch { notice = Notice(text: "Не удалось отправить") }
    }

    /// Варианты перевода русского слова, найденные в справочнике. Пусто: таких слов в нём нет.
    func lookUp(_ word: String) async throws(LessonFailure) -> [WordDraft] {
        guard let dictionary = store.dictionary else { throw .other }
        guard let key = Keychain.apiKey else { throw .noKey }
        var request = LessonRequest.upload(key: key)
        guard let body = try? LessonRequest.body(model: Self.model, word: word) else { throw .other }
        request.httpBody = body
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { throw .network }
        return dictionary.drafts(try LessonRequest.parseLookup(data, status: status))
    }

    /// Ключ появился или сменился: разобрать всё, что его ждало.
    func settingsChanged() {
        guard Keychain.apiKey != nil else { return }
        for lesson in (try? store.lessons()) ?? [] where lesson.failure?.needsSettings == true { retry(lesson) }
    }

    func remove(_ lesson: Lesson) throws {
        let label = label(lesson)
        if notice?.lesson == lesson.id { notice = nil }
        try store.remove(lesson)
        count()
        Task { await uploader.cancel(label) }
    }

    func drain() async { await uploader.drain() }

    private func send(_ lesson: Lesson, pages: [LessonPage]) throws {
        notice = nil
        guard let key = Keychain.apiKey else { return fail(lesson, .noKey) }
        guard let body = store.folder(lesson)?.appending(path: "body.json") else { return fail(lesson, .other) }
        try FileManager.default.createDirectory(at: body.deletingLastPathComponent(), withIntermediateDirectories: true)
        // После первой разблокировки: система читает файл и при заблокированном экране.
        try LessonRequest.body(model: Self.model, pages: pages, text: lesson.text)
            .write(to: body, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        lesson.attempts += 1
        try store.setStatus(lesson, .sending)
        uploader.send(LessonRequest.upload(key: key), body: body, label: label(lesson))
        count()
        if !isOnline { notice = Notice(text: "Сохранено, разберу, когда появится сеть") }
    }

    private func label(_ lesson: Lesson) -> String { "\(lesson.id.uuidString)/\(lesson.attempts)" }

    private func finished(_ label: String, _ data: Data, _ status: Int?) {
        guard let id = label.split(separator: "/").first.flatMap({ UUID(uuidString: String($0)) }),
              let lesson = try? store.lesson(id), lesson.status == .sending, self.label(lesson) == label else { return }
        if let body = store.folder(lesson)?.appending(path: "body.json") { try? FileManager.default.removeItem(at: body) }
        guard let status else { return fail(lesson, .network) }
        do {
            let reply = try LessonRequest.parse(data, status: status)
            let added = try store.apply(reply, to: lesson)
            notice = Notice(text: added > 0 ? "Добавлено \(added)" : "Новых слов нет", lesson: lesson.id)
            count()
            onApplied()
        } catch LessonFailure.unreadable where lesson.attempts < 2 {
            let pages = (1...max(1, lesson.pages)).compactMap { store.photo(lesson, page: $0) }.compactMap(LessonPage.init(photo:))
            do { try send(lesson, pages: pages) } catch { fail(lesson, .other) }
        } catch {
            fail(lesson, error as? LessonFailure ?? .other)
        }
    }

    private func fail(_ lesson: Lesson, _ failure: LessonFailure) {
        try? store.setStatus(lesson, .failed, failure: failure)
        notice = Notice(text: failure.text, lesson: lesson.id, failure: failure)
        count()
    }

    /// Урок отмечен как отправленный, а задачи нет: приложение закрыли на полпути.
    func resume() async {
        count()
        guard active > 0 else { return }
        let pending = await uploader.pending()
        // Ответы, пришедшие без нас, система отдаёт сразу после подключения.
        try? await Task.sleep(for: .seconds(5))
        for lesson in (try? store.lessons()) ?? [] where lesson.status == .sending && !pending.contains(label(lesson)) {
            fail(lesson, .network)
        }
    }

    private func count() { active = ((try? store.lessons()) ?? []).count { $0.status == .sending } }
}
