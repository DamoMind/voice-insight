import Foundation
import Combine
import Speech
import AVFoundation

class TranscriptionManager: ObservableObject {
    @Published var currentTranscription: String = ""
    @Published var segments: [TranscriptionSegment] = []
    @Published var isTranscribing: Bool = false
    @Published var liveText: String = "" // real-time partial result

    /// Called when a natural speech pause is detected (isFinal from Apple Speech)
    var onSpeechPause: ((String) -> Void)?

    weak var audioRecorder: AudioRecorder? {
        didSet {
            audioRecorder?.onAudioChunkReady = { [weak self] data in
                // Gemini STT in background for accurate dialect-aware transcription
                self?.transcribeChunkWithGemini(data)
            }
            audioRecorder?.onAudioBuffer = { [weak self] buffer in
                // Apple Speech for real-time live display
                self?.appendBuffer(buffer)
            }
        }
    }

    // MARK: - Apple SFSpeechRecognizer (real-time)
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var isLiveRecognizing = false

    // MARK: - Azure Whisper (accurate, per chunk)
    private let whisperService = WhisperService()

    // Committed text from previous recognition sessions
    private var committedText: String = ""

    func startLiveRecognition(locale: Locale = Locale(identifier: "zh-CN")) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            DispatchQueue.main.async {
                self?.beginRecognitionSession(locale: locale)
            }
        }
    }

    private func beginRecognitionSession(locale: Locale) {
        stopLiveRecognition()
        speechRecognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest?.shouldReportPartialResults = true
        recognitionRequest?.requiresOnDeviceRecognition = false

        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest!) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                DispatchQueue.main.async {
                    let newText = result.bestTranscription.formattedString
                    if newText != self.liveText { self.liveText = newText }
                }
                if result.isFinal {
                    let finalText = result.bestTranscription.formattedString
                    DispatchQueue.main.async {
                        if !finalText.isEmpty {
                            self.committedText += (self.committedText.isEmpty ? "" : "\n") + finalText
                            self.currentTranscription = self.committedText
                            let segment = TranscriptionSegment(timestamp: 0, text: finalText)
                            self.segments.append(segment)
                            // Trigger AI analysis on natural speech pause
                            self.onSpeechPause?(self.currentTranscription)
                        }
                        self.liveText = ""
                    }
                    // Start new session for continuous recognition
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        self.beginRecognitionSession(locale: locale)
                    }
                }
            }
            if error != nil && !(error as NSError?)!.domain.contains("kAFAssistantErrorDomain") {
                // Restart on non-fatal errors
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.beginRecognitionSession(locale: locale)
                }
            }
        }
        isLiveRecognizing = true
        isTranscribing = true
    }

    func appendBuffer(_ buffer: AVAudioPCMBuffer) {
        guard isLiveRecognizing else { return }
        recognitionRequest?.append(buffer)
    }

    func stopLiveRecognition() {
        // Commit any in-flight liveText before cancelling
        if !liveText.isEmpty {
            let text = liveText
            committedText += (committedText.isEmpty ? "" : "\n") + text
            currentTranscription = committedText
            let segment = TranscriptionSegment(timestamp: 0, text: text)
            segments.append(segment)
            liveText = ""
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        isLiveRecognizing = false
    }

    // MARK: - Gemini background chunk transcription
    private var geminiChunkResults: [Int: String] = [:]
    private var geminiChunkIndex: Int = 0
    private var geminiInFlight: Int = 0
    private let geminiLock = NSLock()

    func transcribeChunkWithGemini(_ audioData: Data) {
        let index = geminiChunkIndex
        geminiChunkIndex += 1
        geminiLock.lock(); geminiInFlight += 1; geminiLock.unlock()

        Task {
            defer {
                geminiLock.lock(); geminiInFlight -= 1; geminiLock.unlock()
            }
            do {
                // Write chunk to temp file for Gemini (needs URL)
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("vi_chunk_\(index)_\(UUID().uuidString).wav")
                try audioData.write(to: tmpURL)
                defer { try? FileManager.default.removeItem(at: tmpURL) }

                // Use Vertex proxy for Gemini audio
                let endpoint = SecretsLoader.shared.vertexEndpoint
                let apiKey = SecretsLoader.shared.vertexAPIKey
                let text = try await whisperService.transcribeWithGemini(
                    audioURL: tmpURL, endpoint: endpoint, apiKey: apiKey
                )
                if !text.isEmpty {
                    geminiLock.lock()
                    geminiChunkResults[index] = text
                    geminiLock.unlock()
                    print("[Gemini STT] chunk \(index): \(text.prefix(60))...")
                }
            } catch {
                print("[Gemini STT] chunk \(index) error: \(error)")
            }
        }
    }

    /// Wait for all in-flight Gemini chunks, then return merged result.
    /// Falls back to Apple STT result if Gemini yielded nothing.
    func waitForGeminiAndFinalize() async -> String {
        // Wait up to 15s for in-flight chunks to finish
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            geminiLock.lock()
            let inFlight = geminiInFlight
            geminiLock.unlock()
            if inFlight == 0 { break }
            try? await Task.sleep(nanoseconds: 300_000_000) // 0.3s
        }

        geminiLock.lock()
        let results = geminiChunkResults
        geminiLock.unlock()

        guard !results.isEmpty else {
            // Gemini got nothing — return Apple STT result unchanged
            return currentTranscription
        }

        let merged = results.sorted { $0.key < $1.key }.map { $0.value }.joined(separator: "\n")

        await MainActor.run {
            currentTranscription = merged
            committedText = merged
        }
        return merged
    }

    // MARK: - Reset


    func reset() {
        stopLiveRecognition()
        currentTranscription = ""
        committedText = ""
        segments = []
        isTranscribing = false
        liveText = ""
        geminiChunkResults = [:]
        geminiChunkIndex = 0
        geminiInFlight = 0
    }
}
