import Foundation

public protocol AIChatCompleting: Sendable {
    func complete(
        messages: [AIChatMessage],
        tools: [AIToolDefinition]?,
        jsonMode: Bool
    ) async throws -> AIChatResponse
}

public struct OpenAICompatibleClient: AIChatCompleting, @unchecked Sendable {
    public let configuration: AIConfiguration
    private let session: URLSession

    public init(configuration: AIConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    public func complete(
        messages: [AIChatMessage],
        tools: [AIToolDefinition]? = nil,
        jsonMode: Bool = false
    ) async throws -> AIChatResponse {
        guard configuration.isConfigured else { throw AIError.notConfigured }
        guard let endpoint = configuration.chatCompletionsURL else { throw AIError.invalidBaseURL }

        var body: [String: Any] = [
            "model": configuration.model,
            "messages": messages.map(Self.encode),
            "max_tokens": 32_768
        ]
        let hasImages = messages.contains { !$0.images.isEmpty }

        if let tools, !tools.isEmpty {
            body["tools"] = tools.map(Self.encode(tool:))
            body["tool_choice"] = "auto"
        }
        if jsonMode {
            body["response_format"] = ["type": "json_object"]
        }

        var removedResponseFormat = false
        var tokenAttempt = 0

        while true {
            let (data, response) = try await send(body: body, endpoint: endpoint)
            guard let http = response as? HTTPURLResponse else {
                throw AIError.invalidResponse(AppLocalization.string("没有收到 HTTP 响应"))
            }
            if (200..<300).contains(http.statusCode) {
                return try Self.decodeResponse(data)
            }

            let message = Self.errorMessage(data: data, status: http.statusCode)
            let lowered = message.lowercased()

            if (400..<500).contains(http.statusCode),
               !removedResponseFormat,
               jsonMode,
               lowered.contains("response_format") {
                body.removeValue(forKey: "response_format")
                removedResponseFormat = true
                continue
            }

            if (400..<500).contains(http.statusCode),
               tokenAttempt + 1 < Self.tokenLadder.count,
               Self.mentionsTokenLimit(lowered) {
                tokenAttempt += 1
                body.removeValue(forKey: "max_tokens")
                body.removeValue(forKey: "max_completion_tokens")
                let attempt = Self.tokenLadder[tokenAttempt]
                body[attempt.key] = attempt.value
                continue
            }

            if (400..<500).contains(http.statusCode), tools?.isEmpty == false,
               lowered.contains("tool") || lowered.contains("function calling") {
                throw AIError.toolsUnsupported
            }

            if (400..<500).contains(http.statusCode), hasImages,
               lowered.contains("image") || lowered.contains("vision") || lowered.contains("content type") {
                throw AIError.imagesUnsupported
            }

            throw AIError.http(status: http.statusCode, message: message)
        }
    }

    /// Sends a minimal request so the settings screen can validate the endpoint.
    public func testConnection() async throws -> String {
        let messages: [AIChatMessage] = [
            .system(AppLocalization.string("你是一个连接测试助手。")),
            .user(AppLocalization.string("只回复两个字：正常"))
        ]
        let response = try await complete(messages: messages, tools: nil, jsonMode: false)
        let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw AIError.invalidResponse(AppLocalization.string("服务返回了空内容"))
        }
        return text
    }

    /// Output-token parameter names and limits, most capable first. Some
    /// gateways only accept `max_completion_tokens`; others cap the value.
    private static let tokenLadder: [(key: String, value: Int)] = [
        ("max_tokens", 32_768),
        ("max_completion_tokens", 32_768),
        ("max_tokens", 16_384),
        ("max_completion_tokens", 16_384),
        ("max_tokens", 8_192),
        ("max_completion_tokens", 8_192),
        ("max_tokens", 4_096)
    ]

    private static func mentionsTokenLimit(_ message: String) -> Bool {
        message.contains("max_tokens")
            || message.contains("max_completion_tokens")
            || message.contains("max output")
            || message.contains("maximum output")
            || message.contains("output tokens")
            || message.contains("maximum context")
            || message.contains("context length")
    }

    // MARK: - Transport

    private func send(body: [String: Any], endpoint: URL) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection {
            throw AIError.transport(AppLocalization.string("系统阻止了明文 HTTP 连接。请改用 HTTPS，或使用 localhost / 局域网地址。"))
        } catch {
            throw AIError.transport(error.localizedDescription)
        }
    }

    // MARK: - Encoding

    private static func encode(_ message: AIChatMessage) -> [String: Any] {
        var result: [String: Any] = ["role": message.role.rawValue]

        switch message.role {
        case .assistant where !message.toolCalls.isEmpty:
            result["content"] = message.text.isEmpty ? NSNull() : message.text
            result["tool_calls"] = message.toolCalls.map { call -> [String: Any] in
                [
                    "id": call.id,
                    "type": "function",
                    "function": [
                        "name": call.name,
                        "arguments": call.arguments
                    ]
                ]
            }
        case .tool:
            result["content"] = message.text
            result["tool_call_id"] = message.toolCallID ?? ""
        case _ where !message.images.isEmpty:
            var parts: [[String: Any]] = []
            if !message.text.isEmpty {
                parts.append(["type": "text", "text": message.text])
            }
            for image in message.images {
                let encoded = image.data.base64EncodedString()
                parts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:\(image.mimeType);base64,\(encoded)"]
                ])
            }
            result["content"] = parts
        default:
            result["content"] = message.text
        }

        return result
    }

    private static func encode(tool: AIToolDefinition) -> [String: Any] {
        let parameters: Any
        if let data = tool.parametersJSON.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            parameters = object
        } else {
            parameters = ["type": "object", "properties": [:]]
        }
        return [
            "type": "function",
            "function": [
                "name": tool.name,
                "description": tool.description,
                "parameters": parameters
            ]
        ]
    }

    // MARK: - Decoding

    private static func decodeResponse(_ data: Data) throws -> AIChatResponse {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            let preview = String(data: data, encoding: .utf8).map { String($0.prefix(400)) } ?? ""
            throw AIError.invalidResponse(preview.isEmpty ? AppLocalization.string("响应不是有效的 JSON") : preview)
        }

        let content = text(from: message["content"])
        let calls = (message["tool_calls"] as? [[String: Any]] ?? []).compactMap { raw -> AIToolCall? in
            let id = raw["id"] as? String ?? UUID().uuidString
            guard let function = raw["function"] as? [String: Any],
                  let name = function["name"] as? String, !name.isEmpty else { return nil }
            return AIToolCall(
                id: id,
                name: name,
                arguments: arguments(from: function["arguments"])
            )
        }
        return AIChatResponse(
            content: content,
            toolCalls: calls,
            finishReason: first["finish_reason"] as? String
        )
    }

    private static func text(from value: Any?) -> String {
        if let string = value as? String { return string }
        if let parts = value as? [[String: Any]] {
            return parts.compactMap { part in
                part["text"] as? String
            }.joined()
        }
        return ""
    }

    private static func arguments(from value: Any?) -> String {
        if let string = value as? String { return string }
        if let value,
           JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return "{}"
    }

    private static func errorMessage(data: Data, status: Int) -> String {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = root["error"] as? [String: Any],
               let message = error["message"] as? String,
               !message.isEmpty {
                return String(message.prefix(600))
            }
            if let message = root["message"] as? String, !message.isEmpty {
                return String(message.prefix(600))
            }
        }
        let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !raw.isEmpty { return String(raw.prefix(600)) }
        return HTTPURLResponse.localizedString(forStatusCode: status)
    }
}
