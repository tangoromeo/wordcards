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
        return try body(model: model, system: LessonReply.prompt, content: content, schema: LessonReply.schema, effort: "medium", maxTokens: 32000)
    }

    /// Одно русское слово. Уходит только оно само.
    public static func body(model: LessonModel, word: String) throws -> Data {
        try body(model: model, system: WordLookup.prompt, content: [["type": "text", "text": word]],
                 schema: WordLookup.schema, effort: "low", maxTokens: 8000)
    }

    private static func body(
        model: LessonModel, system: String, content: [[String: Any]], schema: [String: Any], effort: String, maxTokens: Int
    ) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "model": model.rawValue,
            "max_tokens": maxTokens,
            // Только сам Anthropic: иначе фото может уйти к другому хостингу той же модели.
            "provider": ["only": ["anthropic"], "require_parameters": true],
            "system": system,
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": effort, "format": ["type": "json_schema", "schema": schema]],
        ])
    }

    public static func parse(_ data: Data, status: Int) throws(LessonFailure) -> LessonReply {
        var reply: LessonReply = try answer(data, status: status)
        reply.items.removeAll { !Hebrew.hasLetters($0.hebrew) }
        reply.sentences.removeAll { !Hebrew.hasLetters($0.hebrew) }
        if reply.items.isEmpty && reply.sentences.isEmpty { throw .empty }
        return reply
    }

    public static func parseLookup(_ data: Data, status: Int) throws(LessonFailure) -> WordLookup {
        try answer(data, status: status)
    }

    private static func answer<T: Decodable>(_ data: Data, status: Int) throws(LessonFailure) -> T {
        guard status == 200 else { throw failure(data, status: status) }
        // OpenRouter может вернуть ошибку и с кодом 200.
        if let code = problem(data)?.status { throw failure(data, status: code) }
        guard let message = try? JSONDecoder().decode(Message.self, from: data), message.stop_reason == "end_turn",
              let text = message.content.last(where: { $0.type == "text" })?.text,
              let reply = try? JSONDecoder().decode(T.self, from: Data(text.utf8))
        else { throw .unreadable }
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

    private struct Message: Decodable {
        struct Block: Decodable { var type: String; var text: String? }
        var stop_reason: String?
        var content: [Block]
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
