import Foundation

/// Отправка через системную загрузку: продолжается, когда приложение свёрнуто или выгружено,
/// и сама ждёт сети. Ответ приходит в `onFinish`, в том числе после перезапуска.
@MainActor
final class Uploader: NSObject {
    static let identifier = "com.tyrex.hebrewcards.lessons"

    /// Метка задачи, ответ, код HTTP (nil: до сервера не дошло).
    var onFinish: ((String, Data, Int?) -> Void)?
    private var received: [Int: Data] = [:]
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isDrained = false

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        // Модель думает молча; по таймауту система повторила бы запрос, а он платный.
        config.timeoutIntervalForRequest = 15 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    /// Метки незаконченных задач. Первый вызов заодно подключает задачи прошлого запуска.
    func pending() async -> Set<String> {
        Set(await session.allTasks.compactMap(\.taskDescription))
    }

    func send(_ request: URLRequest, body: URL, label: String) {
        let task = session.uploadTask(with: request, fromFile: body)
        task.taskDescription = label
        task.resume()
    }

    func cancel(_ label: String) async {
        for task in await session.allTasks where task.taskDescription == label { task.cancel() }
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
        let id = dataTask.taskIdentifier
        MainActor.assumeIsolated { received[id, default: Data()].append(data) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier, label = task.taskDescription ?? ""
        let status = error == nil ? (task.response as? HTTPURLResponse)?.statusCode : nil
        let cancelled = (error as? URLError)?.code == .cancelled
        MainActor.assumeIsolated {
            let data = received.removeValue(forKey: id) ?? Data()
            if !cancelled { onFinish?(label, data, status) }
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
