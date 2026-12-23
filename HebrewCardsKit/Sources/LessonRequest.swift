import Foundation

public enum LessonModel: String, CaseIterable, Sendable {
    case opus = "claude-opus-5-6"
    case sonnet = "claude-sonnet-5-6"

    public var name: String {
        switch self {
        case .opus: "Claude Opus 5.6"
        case .sonnet: "Claude Sonnet 5.6"
        }
    }
}

/// Запрос к Anthropic Messages API и разбор ответа, без сети.
public enum LessonRequest {
    private static let host = URL(string: "https://api.anthropic.com")!

    public static func upload(key: String) -> URLRequest {
        var request = request("v1/messages", key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        return request
    }

    /// Бесплатная проверка ключа: сведения о модели.
    public static func check(key: String, model: LessonModel) -> URLRequest {
        var request = request("v1/models/\(model.rawValue)", key: key)
        request.timeoutInterval = 20
        return request
    }

    private static func request(_ path: String, key: String) -> URLRequest {
        var request = URLRequest(url: host.appending(path: path))
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        return request
    }

    public static func body(model: LessonModel, pages: [LessonPage], text: String?) throws -> Data {
        var content: [[String: Any]] = pages.map {
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": $0.jpeg.base64EncodedString()]]
        }
        let sizes = pages.enumerated().map { "Image \($0 + 1): \($1.width)x\($1.height) pixels." }
        content.append(["type": "text", "text": text.map { "Pasted text:\n\n" + $0 } ?? sizes.joined(separator: "\n")])
        return try JSONSerialization.data(withJSONObject: [
            "model": model.rawValue,
            "max_tokens": 32000,
            "system": LessonReply.prompt,
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": "medium", "format": ["type": "json_schema", "schema": LessonReply.schema]],
        ])
    }

    public static func parse(_ data: Data, status: Int) throws(LessonFailure) -> LessonReply {
        guard status == 200 else { throw failure(data, status: status) }
        struct Message: Decodable {
            struct Block: Decodable { var type: String; var text: String? }
            var stop_reason: String?
            var content: [Block]
        }
        guard let message = try? JSONDecoder().decode(Message.self, from: data), message.stop_reason == "end_turn",
              let text = message.content.last(where: { $0.type == "text" })?.text,
              var reply = try? JSONDecoder().decode(LessonReply.self, from: Data(text.utf8))
        else { throw .unreadable }
        reply.items.removeAll { !Hebrew.hasLetters($0.hebrew) }
        reply.sentences.removeAll { !Hebrew.hasLetters($0.hebrew) }
        if reply.items.isEmpty && reply.sentences.isEmpty { throw .empty }
        return reply
    }

    public static func failure(_ data: Data, status: Int) -> LessonFailure {
        struct Reply: Decodable {
            struct Problem: Decodable { var message: String }
            var error: Problem
        }
        let message = (try? JSONDecoder().decode(Reply.self, from: data))?.error.message.lowercased() ?? ""
        if status == 402 || message.contains("credit balance") { return .noMoney }
        return switch status {
        case 401, 403: .badKey
        case 404: .noModel
        case 429, 500...599: .busy
        default: .other
        }
    }
}
