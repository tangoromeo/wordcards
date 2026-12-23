import Foundation

public enum LessonModel: String, CaseIterable, Sendable {
    case opus = "anthropic/claude-opus-5.6"
    case sonnet = "anthropic/claude-sonnet-5.6"

    public var name: String {
        switch self {
        case .opus: "Claude Opus 5.6"
        case .sonnet: "Claude Sonnet 5.6"
        }
    }
}

/// Запрос к OpenRouter в формате Anthropic Messages и разбор ответа, без сети.
public enum LessonRequest {
    private static let host = URL(string: "https://openrouter.ai/api/v1")!

    public static func upload(key: String) -> URLRequest {
        var request = request("messages", key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        return request
    }

    /// Бесплатная проверка: сведения о самом ключе.
    public static func check(key: String) -> URLRequest {
        var request = request("key", key: key)
        request.timeoutInterval = 20
        return request
    }

    private static func request(_ path: String, key: String) -> URLRequest {
        var request = URLRequest(url: host.appending(path: path))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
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
            // Только сам Anthropic: иначе фото может уйти к другому хостингу той же модели.
            "provider": ["only": ["anthropic"], "require_parameters": true],
            "system": LessonReply.prompt,
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": "medium", "format": ["type": "json_schema", "schema": LessonReply.schema]],
        ])
    }

    public static func parse(_ data: Data, status: Int) throws(LessonFailure) -> LessonReply {
        guard status == 200 else { throw failure(data, status: status) }
        // OpenRouter может вернуть ошибку и с кодом 200.
        if let code = problem(data)?.status { throw failure(data, status: code) }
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
        switch status {
        case 402: .noMoney
        case 401, 403: .badKey
        case 404: .noModel
        case 429, 500...599: .busy
        default: .other
        }
    }

    private struct Problem: Decodable {
        var type: String?
        var code: Int?

        var status: Int {
            if let code { return code }
            return switch type {
            case "authentication_error", "permission_error": 401
            case "billing_error": 402
            case "not_found_error": 404
            case "rate_limit_error", "overloaded_error", "api_error": 529
            default: 400
            }
        }
    }

    private static func problem(_ data: Data) -> Problem? {
        struct Reply: Decodable { var error: Problem }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.error
    }
}
