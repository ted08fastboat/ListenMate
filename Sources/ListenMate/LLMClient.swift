import Foundation

/// 极简的 OpenAI 兼容 Chat Completions 客户端。
final class LLMClient {
    static let shared = LLMClient()

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 100
        cfg.timeoutIntervalForResource = 180
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
    }

    func chat(messages: [ChatMessage],
              config: LLMConfig,
              maxTokens: Int? = nil,
              temperature: Double = 0.2) async throws -> String {
        guard config.isConfigured else { throw LLMError.notConfigured }
        guard let url = config.chatURL else { throw LLMError.badURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !config.apiKey.isEmpty {
            req.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        }

        var body: [String: Any] = [
            "model": config.model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "temperature": temperature,
            "stream": false
        ]
        if let maxTokens { body["max_tokens"] = maxTokens }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw LLMError.decode }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            let snippet = text.count > 300 ? String(text.prefix(300)) + "…" : text
            Log.write("LLM HTTP \(http.statusCode): \(snippet)")
            throw LLMError.http(http.statusCode, snippet)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw LLMError.decode
        }

        var content = message["content"] as? String ?? ""
        // 兼容部分推理模型：content 为空时退回到 reasoning_content
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let reasoning = message["reasoning_content"] as? String, !reasoning.isEmpty {
            content = reasoning
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LLMError.emptyResponse }
        return trimmed
    }

    /// 拉取服务商提供的模型列表（GET {baseURL}/models，OpenAI 兼容格式）。
    func listModels(config: LLMConfig) async throws -> [String] {
        guard let url = config.modelsURL else { throw LLMError.badURL }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !config.apiKey.isEmpty {
            req.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw LLMError.decode }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            let snippet = text.count > 200 ? String(text.prefix(200)) + "…" : text
            throw LLMError.http(http.statusCode, snippet)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LLMError.decode
        }
        var ids: [String] = []
        if let arr = json["data"] as? [[String: Any]] {
            ids = arr.compactMap { $0["id"] as? String }
        } else if let arr = json["models"] as? [[String: Any]] {
            ids = arr.compactMap { ($0["name"] as? String) ?? ($0["id"] as? String) }
        }

        // 过滤掉明显不是对话模型的条目
        let blocked = ["embed", "whisper", "tts", "dall-e", "moderation", "rerank",
                       "realtime", "transcrib", "speech", "audio", "image", "ocr", "sora", "-asr", "asr-"]
        var unique = Set<String>()
        for raw in ids {
            var id = raw
            if id.hasPrefix("models/") { id = String(id.dropFirst("models/".count)) }
            let low = id.lowercased()
            if blocked.contains(where: { low.contains($0) }) { continue }
            if !id.isEmpty { unique.insert(id) }
        }
        let sorted = unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        guard !sorted.isEmpty else { throw LLMError.emptyResponse }
        return sorted
    }
}
