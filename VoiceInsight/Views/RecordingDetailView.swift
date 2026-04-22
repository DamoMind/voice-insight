import SwiftUI
import AVFoundation
import Speech

struct RecordingDetailView: View {
    let recording: Recording
    @EnvironmentObject var recordingStore: RecordingStore
    @State private var selectedTab = 0
    @State private var isPlaying = false
    @State private var playbackProgress: Double = 0
    @State private var audioPlayer: AVAudioPlayer?
    @State private var playbackTimer: Timer?
    @State private var isRetranscribing = false
    @State private var isReanalyzing = false
    @State private var isGeminiTranscribing = false
    @State private var currentTranscription: String = ""
    @State private var currentAnalysis: AIAnalysis? = nil
    @State private var showDeleteConfirm = false
    @Environment(\.dismiss) private var dismiss
    private let llmService = LLMService()

    private var audioURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings")
            .appendingPathComponent(recording.audioFileName)
    }

    var body: some View {
        ZStack {
            AppTheme.bgL0.ignoresSafeArea()

            VStack(spacing: 0) {
                // Segmented control
                Picker("", selection: $selectedTab) {
                    Text("摘要").tag(0)
                    Text("转录").tag(1)
                    Text("分析").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, AppTheme.contentPadding)
                .padding(.vertical, 12)

                // Content
                ScrollView {
                    switch selectedTab {
                    case 0: summaryTab
                    case 1: transcriptionTab
                    case 2: analysisTab
                    default: EmptyView()
                    }
                }

                // Playback bar
                playbackBar
            }
        }
        .navigationTitle(recording.title.isEmpty ? "录音详情" : recording.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            currentTranscription = recording.transcription
            currentAnalysis = recording.aiAnalysis
        }
        .confirmationDialog("删除录音", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let index = recordingStore.recordings.firstIndex(where: { $0.id == recording.id }) {
                    recordingStore.delete(at: IndexSet(integer: index))
                }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后无法恢复，包括音频文件。")
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(action: exportText) {
                        Label("导出文本", systemImage: "square.and.arrow.up")
                    }
                    Button(action: shareAnalysis) {
                        Label("分享 AI 摘要", systemImage: "brain")
                    }
                    Button(role: .destructive, action: { showDeleteConfirm = true }) {
                        Label("删除录音", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(AppTheme.textSecondary)
                }
            }
        }
        .onDisappear {
            audioPlayer?.stop()
            playbackTimer?.invalidate()
        }
    }

    // MARK: - Summary Tab
    private var summaryTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let analysis = currentAnalysis, !analysis.summary.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("一句话总结", systemImage: "text.quote")
                        .font(.headline)
                        .foregroundColor(AppTheme.accentBlue)

                    Text(analysis.summary)
                        .font(.body)
                        .foregroundColor(AppTheme.textPrimary)
                }
                .padding()
                .background(AppTheme.bgL1)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius))

                if !analysis.suggestedActions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("行动项", systemImage: "checkmark.circle")
                            .font(.headline)
                            .foregroundColor(AppTheme.successGreen)

                        ForEach(analysis.suggestedActions, id: \.self) { action in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "square")
                                    .foregroundColor(AppTheme.textSecondary)
                                    .font(.caption)
                                Text(action)
                                    .foregroundColor(AppTheme.textPrimary)
                            }
                        }
                    }
                    .padding()
                    .background(AppTheme.bgL1)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius))
                }
            } else {
                Text("无 AI 分析数据")
                    .foregroundColor(AppTheme.textPlaceholder)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 40)
            }
        }
        .padding(.horizontal, AppTheme.contentPadding)
    }

    // MARK: - Transcription Tab
    private var transcriptionTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            if currentTranscription.isEmpty {
                VStack(spacing: 12) {
                    Text("无转录内容")
                        .foregroundColor(AppTheme.textPlaceholder)
                        .frame(maxWidth: .infinity, alignment: .center)
                    if FileManager.default.fileExists(atPath: audioURL.path) {
                        VStack(spacing: 10) {
                            Button {
                                retranscribe()
                            } label: {
                                if isRetranscribing {
                                    HStack(spacing: 8) {
                                        ProgressView().scaleEffect(0.8).tint(.white)
                                        Text("转录中…")
                                    }
                                } else {
                                    Label("重新转录", systemImage: "waveform.badge.mic")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.accentBlue)
                            .disabled(isRetranscribing || isGeminiTranscribing)

                            Button {
                                geminiTranscribe()
                            } label: {
                                if isGeminiTranscribing {
                                    HStack(spacing: 8) {
                                        ProgressView().scaleEffect(0.8).tint(.white)
                                        Text("Gemini 转录中…")
                                    }
                                } else {
                                    Label("Gemini 转录（方言）", systemImage: "sparkles")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                            .disabled(isRetranscribing || isGeminiTranscribing)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            } else {
                Text(currentTranscription)
                    .font(.system(size: 16))
                    .foregroundColor(AppTheme.textPrimary)
                    .lineSpacing(8)
                    .textSelection(.enabled)

                if FileManager.default.fileExists(atPath: audioURL.path) {
                    HStack(spacing: 16) {
                        Spacer()
                        Button {
                            retranscribe()
                        } label: {
                            if isRetranscribing {
                                HStack(spacing: 6) {
                                    ProgressView().scaleEffect(0.7).tint(AppTheme.accentBlue)
                                    Text("转录中…").font(.footnote).foregroundColor(AppTheme.textSecondary)
                                }
                            } else {
                                Label("重新转录", systemImage: "waveform.badge.mic")
                                    .font(.footnote)
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                        }
                        .disabled(isRetranscribing || isGeminiTranscribing)

                        Button {
                            geminiTranscribe()
                        } label: {
                            if isGeminiTranscribing {
                                HStack(spacing: 6) {
                                    ProgressView().scaleEffect(0.7).tint(.purple)
                                    Text("Gemini…").font(.footnote).foregroundColor(.purple)
                                }
                            } else {
                                Label("Gemini（方言）", systemImage: "sparkles")
                                    .font(.footnote)
                                    .foregroundColor(.purple)
                            }
                        }
                        .disabled(isRetranscribing || isGeminiTranscribing)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, AppTheme.contentPadding)
    }

    // MARK: - Analysis Tab
    private var analysisTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let analysis = currentAnalysis {
                if !analysis.keyPoints.isEmpty {
                    AnalysisSectionView(icon: "💡", title: "关键要点", items: analysis.keyPoints, color: AppTheme.accentBlue)
                }
                if !analysis.pendingItems.isEmpty {
                    AnalysisSectionView(icon: "⚠️", title: "待确认", items: analysis.pendingItems, color: AppTheme.warningYellow)
                }
                if !analysis.suggestedActions.isEmpty {
                    AnalysisSectionView(icon: "📋", title: "建议动作", items: analysis.suggestedActions, color: AppTheme.successGreen)
                }

                Button {
                    reanalyze()
                } label: {
                    if isReanalyzing {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8).tint(AppTheme.accentBlue)
                            Text("分析中…").font(.footnote).foregroundColor(AppTheme.textSecondary)
                        }
                    } else {
                        Label("重新 AI 分析", systemImage: "brain")
                            .font(.footnote)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
                .disabled(isReanalyzing || currentTranscription.isEmpty)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 8)
            } else {
                VStack(spacing: 12) {
                    Text("无 AI 分析数据")
                        .foregroundColor(AppTheme.textPlaceholder)
                        .frame(maxWidth: .infinity, alignment: .center)
                    if !currentTranscription.isEmpty {
                        Button {
                            reanalyze()
                        } label: {
                            if isReanalyzing {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.8).tint(.white)
                                    Text("分析中…")
                                }
                            } else {
                                Label("重新 AI 分析", systemImage: "brain")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.accentBlue)
                        .disabled(isReanalyzing)
                    } else {
                        Text("请先完成转录再进行 AI 分析")
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }
        }
        .padding(.horizontal, AppTheme.contentPadding)
    }

    // MARK: - Playback Bar
    private var playbackBar: some View {
        VStack(spacing: 8) {
            Divider().background(AppTheme.textPlaceholder)

            HStack(spacing: 16) {
                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundColor(AppTheme.textPrimary)
                }

                Slider(value: $playbackProgress, in: 0...1)
                    .tint(AppTheme.accentBlue)

                Text(formatDuration(recording.duration))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(AppTheme.textSecondary)
            }
            .padding(.horizontal, AppTheme.contentPadding)
            .padding(.bottom, 8)
        }
        .background(AppTheme.bgL1)
    }

    // MARK: - Retry Actions
    private func retranscribe() {
        guard !isRetranscribing, FileManager.default.fileExists(atPath: audioURL.path) else { return }
        isRetranscribing = true
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { self.isRetranscribing = false }
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) else {
                DispatchQueue.main.async { self.isRetranscribing = false }
                return
            }
            let request = SFSpeechURLRecognitionRequest(url: self.audioURL)
            request.shouldReportPartialResults = false
            recognizer.recognitionTask(with: request) { result, error in
                DispatchQueue.main.async {
                    self.isRetranscribing = false
                    if let result = result, result.isFinal {
                        let text = result.bestTranscription.formattedString
                        self.currentTranscription = text
                        var updated = self.recording
                        updated.transcription = text
                        self.recordingStore.update(updated)
                        // Auto re-analyze after retranscription
                        self.reanalyze()
                    }
                }
            }
        }
    }

    private func geminiTranscribe() {
        guard !isGeminiTranscribing, FileManager.default.fileExists(atPath: audioURL.path) else { return }
        isGeminiTranscribing = true
        let provider = SettingsManager.shared.apiProvider
        let apiKey = SettingsManager.shared.effectiveApiKey(for: provider)
        let endpoint = SettingsManager.shared.effectiveEndpoint(for: provider)
        let whisper = WhisperService()
        Task {
            do {
                let text = try await whisper.transcribeWithGemini(audioURL: audioURL, endpoint: endpoint, apiKey: apiKey)
                await MainActor.run {
                    self.isGeminiTranscribing = false
                    if !text.isEmpty {
                        self.currentTranscription = text
                        var updated = self.recording
                        updated.transcription = text
                        self.recordingStore.update(updated)
                        self.reanalyze()
                    }
                }
            } catch {
                await MainActor.run {
                    self.isGeminiTranscribing = false
                    print("[Gemini Transcribe] error: \(error)")
                }
            }
        }
    }

    private func reanalyze() {
        guard !isReanalyzing, !currentTranscription.isEmpty else { return }
        isReanalyzing = true
        let provider = SettingsManager.shared.apiProvider
        let apiKey = SettingsManager.shared.effectiveApiKey(for: provider)
        let model = (SettingsManager.shared.selectedModel ?? "").isEmpty
            ? provider.defaultModel
            : SettingsManager.shared.selectedModel!
        let text = currentTranscription
        Task {
            do {
                let response = try await llmService.analyzeNonStream(text: text, apiKey: apiKey, provider: provider, model: model)
                let analysis = parseAnalysis(response)
                await MainActor.run {
                    self.currentAnalysis = analysis
                    self.isReanalyzing = false
                    var updated = self.recording
                    updated.aiAnalysis = analysis
                    self.recordingStore.update(updated)
                }
            } catch {
                await MainActor.run { self.isReanalyzing = false }
            }
        }
    }

    private func parseAnalysis(_ text: String) -> AIAnalysis {
        var analysis = AIAnalysis()
        var currentSection = ""
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("关键要点") || trimmed.contains("Key Points") { currentSection = "key" }
            else if trimmed.contains("待确认") || trimmed.contains("Pending") { currentSection = "pending" }
            else if trimmed.contains("建议") || trimmed.contains("Action") || trimmed.contains("Suggest") { currentSection = "action" }
            else if trimmed.contains("总结") || trimmed.contains("Summary") { currentSection = "summary" }
            else if trimmed.hasPrefix("•") || trimmed.hasPrefix("-") || trimmed.hasPrefix("*") {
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

    // MARK: - Actions
    private func togglePlayback() {
        if isPlaying {
            audioPlayer?.pause()
            playbackTimer?.invalidate()
            isPlaying = false
        } else {
            let audioURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Recordings")
                .appendingPathComponent(recording.audioFileName)

            guard FileManager.default.fileExists(atPath: audioURL.path) else { return }

            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)
                audioPlayer = try AVAudioPlayer(contentsOf: audioURL)
                audioPlayer?.play()
                isPlaying = true

                playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                    if let player = audioPlayer {
                        playbackProgress = player.currentTime / player.duration
                        if !player.isPlaying {
                            isPlaying = false
                            playbackTimer?.invalidate()
                        }
                    }
                }
            } catch {
                print("Playback error: \(error)")
            }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let m = Int(duration) / 60
        let s = Int(duration) % 60
        return String(format: "%d:%02d", m, s)
    }

    private func exportText() {
        // Share sheet with transcription text
        let text = recording.transcription
        let ac = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first?.rootViewController?.present(ac, animated: true)
    }

    private func shareAnalysis() {
        guard let analysis = recording.aiAnalysis else { return }
        var text = "📋 \(recording.title)\n\n"
        if !analysis.summary.isEmpty { text += "总结: \(analysis.summary)\n\n" }
        if !analysis.keyPoints.isEmpty {
            text += "💡 关键要点:\n" + analysis.keyPoints.map { "• \($0)" }.joined(separator: "\n") + "\n\n"
        }
        if !analysis.suggestedActions.isEmpty {
            text += "📋 行动项:\n" + analysis.suggestedActions.map { "□ \($0)" }.joined(separator: "\n")
        }
        let ac = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first?.rootViewController?.present(ac, animated: true)
    }
}
