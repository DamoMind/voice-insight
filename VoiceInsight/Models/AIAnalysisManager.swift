import Foundation
import Combine

class AIAnalysisManager: ObservableObject {
    @Published var currentAnalysis: AIAnalysis = AIAnalysis()
    @Published var isAnalyzing: Bool = false
    @Published var streamingText: String = ""

    weak var transcriptionManager: TranscriptionManager? {
        didSet { setupPauseCallback() }
    }

    /// Called when a final analysis completes (after recording ends) — for persisting to store
    var onFinalAnalysisComplete: ((AIAnalysis) -> Void)?
    private var isFinalAnalysis = false

    private let llmService = LLMService()
    private var lastAnalyzedLength: Int = 0
    private var debounceTask: Task<Void, Never>?
    private let minNewCharsToAnalyze: Int = 10
    private let debounceDelay: TimeInterval = 1.5

    private func setupPauseCallback() {
        transcriptionManager?.onSpeechPause = { [weak self] transcription in
            self?.analyzeOnPause(transcription)
        }
    }

    /// Only send the last N characters to AI — prevents context bloat for all-day sessions
    private let maxContextChars: Int = 2000

    func analyzeOnPause(_ transcription: String) {
        guard !transcription.isEmpty,
              transcription.count > lastAnalyzedLength + minNewCharsToAnalyze else { return }

        // Debounce: wait briefly in case more speech follows immediately
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((self?.debounceDelay ?? 1.5) * 1_000_000_000))
            guard !Task.isCancelled, let self = self else { return }
            self.lastAnalyzedLength = transcription.count
            // Only send recent context to avoid bloat in long sessions
            let context = transcription.count > self.maxContextChars
                ? "...\(transcription.suffix(self.maxContextChars))"
                : transcription
            self.analyze(context)
        }
    }

    func analyzeIfNeeded() {
        guard let transcription = transcriptionManager?.currentTranscription,
              !transcription.isEmpty,
              transcription.count > lastAnalyzedLength + minNewCharsToAnalyze else { return }

        lastAnalyzedLength = transcription.count
        analyze(transcription)
    }

    func analyzeFinal(_ text: String) {
        isFinalAnalysis = true
        analyze(text)
    }

    func analyze(_ text: String) {
        let provider = SettingsManager.shared.apiProvider
        let apiKey = SettingsManager.shared.effectiveApiKey(for: provider)
        print("[AIAnalysis] Starting analysis, provider=\(provider), textLen=\(text.count)")

        isAnalyzing = true
        streamingText = ""

        Task {
            do {
                let model = (SettingsManager.shared.selectedModel ?? "").isEmpty
                    ? provider.defaultModel
                    : SettingsManager.shared.selectedModel!
                let fullResponse = try await llmService.analyzeNonStream(
                    text: text,
                    apiKey: apiKey,
                    provider: provider,
                    model: model
                )
                print("[AIAnalysis] Got response: \(fullResponse.prefix(100))")
                let analysis = self.parseAnalysis(fullResponse)
                await MainActor.run {
                    self.streamingText = fullResponse
                    self.currentAnalysis = analysis
                    self.isAnalyzing = false
                    if self.isFinalAnalysis {
                        self.isFinalAnalysis = false
                        self.onFinalAnalysisComplete?(analysis)
                    }
                }
            } catch {
                await MainActor.run {
                    self.isAnalyzing = false
                    print("[AIAnalysis] ERROR: \(error)")
                }
            }
        }
    }

    private func parseAnalysis(_ text: String) -> AIAnalysis {
        var analysis = AIAnalysis()
        var currentSection = ""

        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("关键要点") || trimmed.contains("Key Points") {
                currentSection = "key"
            } else if trimmed.contains("待确认") || trimmed.contains("Pending") {
                currentSection = "pending"
            } else if trimmed.contains("建议") || trimmed.contains("Action") || trimmed.contains("Suggest") {
                currentSection = "action"
            } else if trimmed.contains("总结") || trimmed.contains("Summary") {
                currentSection = "summary"
            } else if trimmed.hasPrefix("•") || trimmed.hasPrefix("-") || trimmed.hasPrefix("*") {
                let item = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                switch currentSection {
                case "key": analysis.keyPoints.append(item)
                case "pending": analysis.pendingItems.append(item)
                case "action": analysis.suggestedActions.append(item)
                default: break
                }
            } else if currentSection == "summary" && !trimmed.isEmpty {
                analysis.summary += (analysis.summary.isEmpty ? "" : " ") + trimmed
            }
        }

        return analysis
    }

    func reset() {
        currentAnalysis = AIAnalysis()
        isAnalyzing = false
        streamingText = ""
        lastAnalyzedLength = 0
    }

    func stopTimer() {
        debounceTask?.cancel()
    }
}
