import Foundation

class WhisperService {
    // Built-in Azure Speech STT credentials
    private var azureSpeechKey: String { SecretsLoader.shared.azureSpeechKey }
    private var azureSpeechRegion: String { SecretsLoader.shared.azureSpeechRegion }
    private var azureSpeechEndpoint: String { "https://\(azureSpeechRegion).stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1" }

    /// Transcribe audio - uses Azure Speech STT by default (built-in), falls back to OpenAI Whisper if key provided
    func transcribe(audioData: Data, apiKey: String, language: String? = nil) async throws -> String {
        // Use Azure Speech STT (built-in, no user key needed)
        return try await transcribeWithAzureSpeech(audioData: audioData, language: language)
    }

    /// Transcribe full audio file with speaker diarization using Azure Fast Transcription API
    func transcribeWithDiarization(audioURL: URL, language: String? = nil) async throws -> String {
        let lang = (language == nil || language == "auto") ? "zh-CN" : mapLanguage(language!)
        let endpoint = "https://\(azureSpeechRegion).api.cognitive.microsoft.com/speechtotext/transcriptions:transcribe?api-version=2024-11-15"
        guard let url = URL(string: endpoint) else { throw WhisperError.invalidResponse }

        let audioData = try Data(contentsOf: audioURL)
        let boundary = "Boundary-\(UUID().uuidString)"

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue(azureSpeechKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        // Definition JSON part
        let definition: [String: Any] = [
            "locales": [lang],
            "diarizationEnabled": true,
            "profanityFilterMode": "None"
        ]
        let definitionData = try JSONSerialization.data(withJSONObject: definition)

        var body = Data()
        // Part 1: definition
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"definition\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/json\r\n\r\n".data(using: .utf8)!)
        body.append(definitionData)
        body.append("\r\n".data(using: .utf8)!)
        // Part 2: audio
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"audio\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw WhisperError.invalidResponse }

        if httpResponse.statusCode != 200 {
            let errorBody = String(data: responseData, encoding: .utf8) ?? "Unknown"
            throw WhisperError.apiError(httpResponse.statusCode, errorBody)
        }

        // Parse diarization result
        guard let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let phrases = json["phrases"] as? [[String: Any]] else {
            throw WhisperError.invalidResponse
        }

        var lines: [String] = []
        var lastSpeaker: Int? = nil

        for phrase in phrases {
            let speakerNumber = phrase["speakerNumber"] as? Int ?? 0
            let text: String
            if let nBest = phrase["nBest"] as? [[String: Any]],
               let display = nBest.first?["display"] as? String {
                text = display
            } else {
                continue
            }
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }

            if speakerNumber != lastSpeaker {
                lines.append("\n【说话人\(speakerNumber + 1)】\(text)")
                lastSpeaker = speakerNumber
            } else {
                if var last = lines.last {
                    last += text
                    lines[lines.count - 1] = last
                }
            }
        }

        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func transcribeWithAzureSpeech(_ audioData: Data = Data(), audioData data: Data? = nil, language: String? = nil) async throws -> String {
        let audio = data ?? audioData
        let lang = (language == nil || language == "auto") ? "zh-CN" : mapLanguage(language!)
        let urlStr = "\(azureSpeechEndpoint)?language=\(lang)&format=detailed"
        guard let url = URL(string: urlStr) else { throw WhisperError.invalidResponse }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(azureSpeechKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        request.setValue("audio/wav; codecs=audio/pcm; samplerate=16000", forHTTPHeaderField: "Content-Type")
        request.httpBody = audio

        let (responseData, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else { throw WhisperError.invalidResponse }

        if httpResponse.statusCode != 200 {
            // Fall back to OpenAI Whisper if Azure fails and user has a key
            if let apiKey = KeychainManager.shared.getAPIKey(), !apiKey.isEmpty {
                return try await transcribeWithOpenAI(audioData: audio, apiKey: apiKey, language: language)
            }
            let errorBody = String(data: responseData, encoding: .utf8) ?? "Unknown"
            throw WhisperError.apiError(httpResponse.statusCode, errorBody)
        }

        // Parse Azure response
        if let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any] {
            // Detailed format
            if let nbest = json["NBest"] as? [[String: Any]],
               let display = nbest.first?["Display"] as? String {
                return display
            }
            // Simple format
            if let displayText = json["DisplayText"] as? String {
                return displayText
            }
        }

        throw WhisperError.invalidResponse
    }

    private func mapLanguage(_ code: String) -> String {
        let map = ["zh": "zh-CN", "en": "en-US", "ja": "ja-JP", "ko": "ko-KR",
                   "fr": "fr-FR", "de": "de-DE", "es": "es-ES"]
        return map[code] ?? code
    }

    private func transcribeWithOpenAI(audioData: Data, apiKey: String, language: String? = nil) async throws -> String {
        let endpoint = SettingsManager.shared.customEndpoint ?? "https://api.openai.com/v1"
        let url = URL(string: "\(endpoint)/audio/transcriptions")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let boundary = UUID().uuidString
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()

        // Audio file
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)

        // Model
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"model\"\r\n\r\n".data(using: .utf8)!)
        body.append("whisper-1\r\n".data(using: .utf8)!)

        // Language (optional)
        if let lang = language, lang != "auto" {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"language\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(lang)\r\n".data(using: .utf8)!)
        }

        // Response format
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"response_format\"\r\n\r\n".data(using: .utf8)!)
        body.append("text\r\n".data(using: .utf8)!)

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw WhisperError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw WhisperError.apiError(httpResponse.statusCode, errorBody)
        }

        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw WhisperError.invalidResponse
        }

        return text
    }

    /// Transcribe audio using Gemini multimodal API — better for dialects
    func transcribeWithGemini(audioURL: URL, endpoint: String, apiKey: String) async throws -> String {
        let audioData = try Data(contentsOf: audioURL)
        let base64Audio = audioData.base64EncodedString()

        // Use the configured endpoint (vertex proxy)
        let baseURL = endpoint.hasSuffix("/") ? String(endpoint.dropLast()) : endpoint
        let urlStr = "\(baseURL)/chat/completions"
        guard let url = URL(string: urlStr) else { throw WhisperError.invalidResponse }

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": "gemini-3-flash-preview",
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": "请将这段音频完整转录为文字。支持普通话和中国各地方言（包括北方方言如邯郸话、河北话等）。只输出转录文字，不加任何解释或标点说明，保持原始说话内容。"
                        ],
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": "data:audio/wav;base64,\(base64Audio)"
                            ]
                        ]
                    ]
                ]
            ],
            "max_tokens": 4096
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (responseData, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw WhisperError.invalidResponse }

        if httpResponse.statusCode != 200 {
            let errorBody = String(data: responseData, encoding: .utf8) ?? "Unknown"
            throw WhisperError.apiError(httpResponse.statusCode, errorBody)
        }

        guard let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw WhisperError.invalidResponse
        }

        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func validateAPIKey(_ apiKey: String, endpoint: String? = nil) async -> Bool {
        // Simple validation by making a minimal request
        let base = endpoint ?? "https://api.openai.com/v1"
        guard let url = URL(string: "\(base)/models") else { return false }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }
}

enum WhisperError: LocalizedError {
    case invalidResponse
    case apiError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "无效的 API 响应"
        case .apiError(let code, let message):
            return "API 错误 (\(code)): \(message)"
        }
    }
}
