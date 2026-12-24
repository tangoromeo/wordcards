import Foundation

/// Отправка через системную загрузку: продолжается, когда приложение свёрнуто или выгружено,
/// и сама ждёт сети. Ответ приходит в `onFinish`, в том числе после перезапуска.
@MainActor
final class Uploader: NSObject {
    static let identifier = "com.tyrex.hebrewcards.lessons"

    /// Метка задачи, ответ, код HTTP (nil: до сервера не дошло).
    var onFinish: ((String, Data, Int?) -> Void)?
    private var received: [ObjectIdentifier: Data] = [:]
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isDrained = false

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        // Тишину сервера фоновая сессия этим пределом не ловит, за ней следит Importer.
        config.timeoutIntervalForRequest = 15 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    /// Обычное соединение для ручного повтора: живёт, пока приложение открыто, зато обрыв и тишину видно сразу.
    private lazy var direct: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // Пока модель думает, сервер раз в 10 секунд шлёт пробел.
        config.timeoutIntervalForRequest = 2 * 60
        config.timeoutIntervalForResource = Importer.patience
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private var tasks: [URLSessionTask] {
        get async { await session.allTasks + direct.allTasks }
    }

    /// Метки незаконченных задач. Первый вызов заодно подключает задачи прошлого запуска.
    func pending() async -> Set<String> {
        Set(await tasks.compactMap(\.taskDescription))
    }

    /// Фото ушло на сервер. Без сети запрос просто ждёт, и торопить его незачем.
    func isSent(_ label: String) async -> Bool {
        await tasks.contains { $0.taskDescription == label && $0.countOfBytesSent > 0 }
    }

    func send(_ request: URLRequest, body: URL, label: String, isDirect: Bool) {
        let task = (isDirect ? direct : session).uploadTask(with: request, fromFile: body)
        task.taskDescription = label
        let size = (try? body.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        RequestLog.add("\(RequestLog.short(label)) отправка \(isDirect ? "напрямую" : "в фоне"), \(size) байт")
        task.resume()
    }

    func cancel(_ label: String) async {
        for task in await tasks where task.taskDescription == label { task.cancel() }
    }

    /// Система разбудила приложение, чтобы отдать ответы: дождаться последнего.
    func drain() async {
        _ = session
        if isDrained { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

extension Uploader: URLSessionDataDelegate {
    nonisolated func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = ObjectIdentifier(dataTask)
        MainActor.assumeIsolated { received[id, default: Data()].append(data) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = ObjectIdentifier(task), label = task.taskDescription ?? ""
        let status = error == nil ? (task.response as? HTTPURLResponse)?.statusCode : nil
        let cancelled = (error as? URLError)?.code == .cancelled
        let code = (error as NSError?).map { "\($0.domain) \($0.code)" } ?? "нет"
        let sent = task.countOfBytesSent
        MainActor.assumeIsolated {
            let data = received.removeValue(forKey: id) ?? Data()
            RequestLog.add("\(RequestLog.short(label)) конец, HTTP \(status.map(String.init) ?? "нет"), ошибка \(code), ушло \(sent), пришло \(data.count)")
            if !cancelled { onFinish?(label, data, status) }
        }
    }

    /// Сколько раз система на самом деле обращалась к серверу и где прошло время.
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let label = RequestLog.short(task.taskDescription ?? "")
        for (i, t) in metrics.transactionMetrics.enumerated() {
            func at(_ date: Date?) -> String { date.map { $0.formatted(date: .omitted, time: .standard) } ?? "нет" }
            RequestLog.add("""
                \(label) обращение \(i + 1): \(t.networkProtocolName ?? "?"), начато \(at(t.fetchStartDate)), отправлено \(at(t.requestEndDate)), \
                ответ с \(at(t.responseStartDate)) по \(at(t.responseEndDate))
                """)
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            isDrained = true
            waiters.forEach { $0.resume() }
            waiters = []
        }
    }
}
