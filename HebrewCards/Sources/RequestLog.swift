import Foundation

/// Журнал отправок уроков: времена, размеры и коды. Ни фото, ни текста, ни ключа в нём нет.
/// Лежит в контейнере приложения, его можно прочитать с компьютера по кабелю.
enum RequestLog {
    private static let queue = DispatchQueue(label: "RequestLog")
    private static let maxLines = 300

    static func short(_ label: String) -> String { String(label.prefix(4) + label.suffix(2)) }

    static func add(_ line: String) {
        let stamp = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false))
        queue.async {
            let url = URL.applicationSupportDirectory.appending(path: "requests.log")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            lines.append(stamp + " " + line)
            try? Data(lines.suffix(maxLines).joined(separator: "\n").utf8)
                .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
