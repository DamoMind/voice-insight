import Foundation

/// Flat model catalog shown in Settings UI
struct ModelOption: Identifiable {
    let id: String        // model id used in API calls
    let name: String      // display name
    let provider: APIProvider
}

/// Curated list: models best suited for real-time voice analysis (fast + accurate)
let allAvailableModels: [ModelOption] = [
    ModelOption(id: "gemini-3-flash-preview", name: "Gemini 3 Flash ⚡ 默认", provider: .vertex),
    ModelOption(id: "gpt-4o",                   name: "GPT-4o",                   provider: .azure),
    ModelOption(id: "gpt-4o-mini",              name: "GPT-4o Mini ⚡",           provider: .azure),
]

enum APIProvider: String, CaseIterable, Codable {
    case openai = "OpenAI"
    case claude = "Claude"
    case azure = "Azure OpenAI"
    case gemini = "Google Gemini"
    case vertex = "Vertex AI"
    case custom = "自定义"

    var defaultModel: String {
        switch self {
        case .openai: return "gpt-4o"
        case .claude: return "claude-sonnet-4-20250514"
        case .azure: return "gpt-4o"

        case .gemini: return "models/gemini-2.5-pro"
        case .vertex: return "vertex-gemini/gemini-3-flash-preview"
        case .custom: return "gpt-4o"
        }
    }

    var availableModels: [(id: String, name: String)] {
        switch self {
        case .openai:
            return [
                ("gpt-4.1", "GPT-4.1 ⭐"),
                ("gpt-4.1-mini", "GPT-4.1 Mini ⚡"),
                ("gpt-4o", "GPT-4o"),
                ("o3", "o3"),
                ("o4-mini", "o4 Mini"),
            ]
        case .claude:
            return [
                ("claude-opus-4-20250514", "Claude Opus 4 ⭐"),
                ("claude-sonnet-4-20250514", "Claude Sonnet 4"),
                ("claude-haiku-4-20250514", "Claude Haiku 4"),
            ]
        case .azure:
            return [
                ("gpt-4o", "GPT-4o ⭐"),
                ("gpt-4o-mini", "GPT-4o Mini ⚡"),
                ("gpt-4.1", "GPT-4.1"),
            ]
        case .gemini:
            return [
                ("models/gemini-2.5-pro", "Gemini 2.5 Pro ⭐"),
                ("models/gemini-2.5-flash", "Gemini 2.5 Flash"),
                ("models/gemini-2.0-flash", "Gemini 2.0 Flash"),
            ]
        case .vertex:
            return [
                ("vertex-gemini/gemini-3-flash-preview", "Gemini 3 Flash ⚡ 推荐"),
                ("vertex-gemini/gemini-3.1-pro-preview", "Gemini 3.1 Pro ⭐"),
                ("vertex-gemini/gemini-3-flash-preview", "Gemini 3 Flash"),
                ("vertex-gemini/gemini-2.5-flash", "Gemini 2.5 Flash"),
                ("vertex-gemini/gemini-2.5-pro", "Gemini 2.5 Pro"),
                ("vertex-claude/claude-sonnet-4-6", "Claude Sonnet 4.6"),
                ("vertex-claude/claude-opus-4-6", "Claude Opus 4.6"),
            ]
        case .custom:
            return []
        }
    }
}

class LLMService {
    private let systemPrompt = """
    你正在实时分析一段对话的转录文本。请用以下格式回复：

    ## 关键要点
    • 列出对话中的重要信息点

    ## 待确认事项
    • 列出对话中提到但尚未���认的事项

    ## 建议动作
    • 基于对话内容，建议接下来应该做什么

    ## 总结
    用一两句话概括对话的核心内容。

    保持简洁，每个类别最多5项。使用中文回复。
    """

    // Non-streaming analysis — simpler, more reliable
    // Hardcoded builtin credentials - no UI switching needed
    private var azureBuiltinKey: String { SecretsLoader.shared.azureAPIKey }
    private var azureBuiltinEndpoint: String { SecretsLoader.shared.azureEndpoint }
    private var vertexBuiltinKey: String { SecretsLoader.shared.vertexAPIKey }
    private var vertexBuiltinEndpoint: String { SecretsLoader.shared.vertexEndpoint }

    func analyzeNonStream(text: String, apiKey: String, provider: APIProvider, model: String? = nil) async throws -> String {
        let selectedModel = model ?? provider.defaultModel
        let userKey = apiKey.isEmpty ? KeychainManager.shared.getAPIKey() ?? "" : apiKey
        let (url, headers, body): (URL, [String: String], [String: Any])

        switch provider {
        case .azure:
            let urlStr = "\(azureBuiltinEndpoint)/openai/deployments/\(selectedModel)/chat/completions?api-version=2024-02-15-preview"
            url = URL(string: urlStr)!
            headers = ["api-key": azureBuiltinKey, "Content-Type": "application/json"]
            body = ["messages": [["role": "system", "content": systemPrompt],
                                 ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]],
                    "max_tokens": 2000]
        case .vertex:
            url = URL(string: "\(vertexBuiltinEndpoint)/chat/completions")!
            headers = ["Authorization": "Bearer \(vertexBuiltinKey)", "Content-Type": "application/json"]
            body = ["model": selectedModel,
                    "messages": [["role": "system", "content": systemPrompt],
                                 ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]],
                    "max_tokens": 2000]
        default:
            let endpoint = "https://api.openai.com/v1"
            url = URL(string: "\(endpoint)/chat/completions")!
            headers = ["Authorization": "Bearer \(userKey)", "Content-Type": "application/json"]
            body = ["model": selectedModel,
                    "messages": [["role": "system", "content": systemPrompt],
                                 ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]],
                    "max_tokens": 2000]
        }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let errStr = String(data: data, encoding: .utf8) ?? "unknown"
            print("[LLMService] analyzeNonStream error: \(errStr.prefix(200))")
            throw LLMError.apiError("分析请求失败: \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw LLMError.apiError("响应解析失败")
        }
        return content
    }

    func analyzeStream(text: String, apiKey: String, provider: APIProvider, model: String? = nil, customEndpoint: String? = nil) async throws -> AsyncThrowingStream<String, Error> {
        let selectedModel = model ?? provider.defaultModel
        switch provider {
        case .openai:
            return try await openAIStream(text: text, apiKey: apiKey, endpoint: "https://api.openai.com/v1", model: selectedModel)
        case .custom:
            return try await openAIStream(text: text, apiKey: apiKey, endpoint: customEndpoint ?? "https://api.openai.com/v1", model: selectedModel)
        case .claude:
            return try await claudeStream(text: text, apiKey: apiKey, model: selectedModel)
        case .azure:
            return try await azureStream(text: text, apiKey: azureBuiltinKey, endpoint: azureBuiltinEndpoint, model: selectedModel)
        case .gemini:
            return try await openAIStream(
                text: text,
                apiKey: apiKey,
                endpoint: "https://generativelanguage.googleapis.com/v1beta/openai",
                model: selectedModel,
                authHeader: "Bearer \(apiKey)"
            )
        case .vertex:
            return try await openAIStream(text: text, apiKey: vertexBuiltinKey, endpoint: vertexBuiltinEndpoint, model: selectedModel)
        }
    }

    // MARK: - OpenAI-compatible Streaming
    private func openAIStream(text: String, apiKey: String, endpoint: String, model: String, authHeader: String? = nil) async throws -> AsyncThrowingStream<String, Error> {
        let url = URL(string: "\(endpoint)/chat/completions")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(authHeader ?? "Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]
            ],
            "stream": true,
            "max_tokens": 2000
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (stream, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw LLMError.apiError("API 请求失败")
        }

        return AsyncThrowingStream { continuation in
            Task {
                do {
                    for try await line in stream.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let jsonString = String(line.dropFirst(6))
                        if jsonString == "[DONE]" { break }

                        guard let data = jsonString.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let choices = json["choices"] as? [[String: Any]],
                              let delta = choices.first?["delta"] as? [String: Any],
                              let content = delta["content"] as? String else { continue }

                        continuation.yield(content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    // MARK: - Azure OpenAI Streaming
    private func azureStream(text: String, apiKey: String, endpoint: String, model: String) async throws -> AsyncThrowingStream<String, Error> {
        // Azure endpoint format: https://{resource}.openai.azure.com/openai/deployments/{deployment}/chat/completions?api-version=2024-02-15-preview
        let baseEndpoint = endpoint.isEmpty ? "https://your-resource.openai.azure.com" : endpoint
        let apiVersion = "2024-02-15-preview"
        let urlString = "\(baseEndpoint)/openai/deployments/\(model)/chat/completions?api-version=\(apiVersion)"
        guard let url = URL(string: urlString) else { throw LLMError.apiError("Azure 端点格式无效") }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]
            ],
            "stream": true,
            "max_tokens": 2000
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (stream, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw LLMError.apiError("Azure API 请求失败，检查端点和 Key")
        }

        return AsyncThrowingStream { continuation in
            Task {
                do {
                    for try await line in stream.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let jsonString = String(line.dropFirst(6))
                        if jsonString == "[DONE]" { break }

                        guard let data = jsonString.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let choices = json["choices"] as? [[String: Any]],
                              let delta = choices.first?["delta"] as? [String: Any],
                              let content = delta["content"] as? String else { continue }

                        continuation.yield(content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    // MARK: - Claude Streaming
    private func claudeStream(text: String, apiKey: String, model: String) async throws -> AsyncThrowingStream<String, Error> {
        let url = URL(string: "https://api.anthropic.com/v1/messages")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2000,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": "以下是实时转录的对话内容：\n\n\(text)"]
            ],
            "stream": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (stream, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw LLMError.apiError("Claude API 请求失败")
        }

        return AsyncThrowingStream { continuation in
            Task {
                do {
                    for try await line in stream.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let jsonString = String(line.dropFirst(6))

                        guard let data = jsonString.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let type = json["type"] as? String else { continue }

                        if type == "content_block_delta",
                           let delta = json["delta"] as? [String: Any],
                           let text = delta["text"] as? String {
                            continuation.yield(text)
                        } else if type == "message_stop" {
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

enum LLMError: LocalizedError {
    case apiError(String)

    var errorDescription: String? {
        switch self {
        case .apiError(let message):
            return message
        }
    }
}
