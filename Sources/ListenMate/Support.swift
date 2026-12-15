import Foundation
import AppKit

// MARK: - 日志（同时写入 stdout、系统日志和 ~/Library/Logs/ListenMate.log）

enum Log {
    private static let fileURL: URL = {
        let fm = FileManager.default
        let dir = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ListenMate.log")
    }()

    private static let queue = DispatchQueue(label: "com.listenmate.log")

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func write(_ message: String) {
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        print("ListenMate: \(message)")
        queue.async {
            let data = Data(line.utf8)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}

// MARK: - 识别语言选项

struct LocaleOption: Identifiable {
    let id: String
    let name: String

    static let all: [LocaleOption] = [
        LocaleOption(id: "en-US", name: "英语 · 美式"),
        LocaleOption(id: "en-GB", name: "英语 · 英式"),
        LocaleOption(id: "en-AU", name: "英语 · 澳洲"),
        LocaleOption(id: "zh-CN", name: "中文 · 普通话"),
        LocaleOption(id: "ja-JP", name: "日语"),
        LocaleOption(id: "ko-KR", name: "韩语"),
        LocaleOption(id: "de-DE", name: "德语"),
        LocaleOption(id: "fr-FR", name: "法语"),
        LocaleOption(id: "es-ES", name: "西班牙语")
    ]
}

// MARK: - 通知

extension Notification.Name {
    static let captureQuestion = Notification.Name("ListenMate.captureQuestion")
}

// MARK: - 偏好设置键

enum DefaultsKey {
    static let baseURL = "llm.baseURL"
    static let apiKey = "llm.apiKey"
    static let model = "llm.model"
    static let includeTranscript = "answer.includeTranscript"
    static let locale = "speech.locale"
    static let alwaysOnTop = "window.alwaysOnTop"
}

// MARK: - 大模型配置（OpenAI 兼容接口）

struct LLMConfig {
    var baseURL: String
    var apiKey: String
    var model: String

    static let defaultBaseURL = "https://api.deepseek.com/v1"
    static let defaultModel = "deepseek-chat"

    static var current: LLMConfig {
        let d = UserDefaults.standard
        let base = (d.string(forKey: DefaultsKey.baseURL) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = (d.string(forKey: DefaultsKey.apiKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (d.string(forKey: DefaultsKey.model) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMConfig(
            baseURL: base.isEmpty ? defaultBaseURL : base,
            apiKey: key,
            model: model.isEmpty ? defaultModel : model
        )
    }

    var isLocal: Bool {
        let u = baseURL.lowercased()
        return u.contains("localhost") || u.contains("127.0.0.1") || u.contains("0.0.0.0")
    }

    var isConfigured: Bool { !apiKey.isEmpty || isLocal }

    var chatURL: URL? {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return nil }
        if s.hasSuffix("/chat/completions") { return URL(string: s) }
        return URL(string: s + "/chat/completions")
    }

    /// 模型列表接口：把 `/chat/completions` 换成 `/models`。
    var modelsURL: URL? {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return nil }
        if s.hasSuffix("/chat/completions") { s.removeLast("/chat/completions".count) }
        return URL(string: s + "/models")
    }
}

struct ChatMessage: Codable {
    let role: String
    let content: String
}

enum LLMError: LocalizedError {
    case notConfigured
    case badURL
    case http(Int, String)
    case emptyResponse
    case network(String)
    case decode

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置 API Key，请点右上角齿轮进入设置。"
        case .badURL:
            return "Base URL 格式不正确，请检查设置。"
        case .http(let code, let body):
            switch code {
            case 401: return "API Key 无效或已过期（401）。"
            case 402: return "账户余额不足（402）。"
            case 403: return "没有访问权限（403）。"
            case 404: return "接口地址或模型名不正确（404）。"
            case 429: return "请求过于频繁或额度用尽（429）。"
            default: return "服务返回错误 \(code)：\(body)"
            }
        case .emptyResponse:
            return "模型返回了空内容，请再试一次。"
        case .network(let msg):
            return "网络错误：\(msg)"
        case .decode:
            return "无法解析模型返回的数据。"
        }
    }
}
