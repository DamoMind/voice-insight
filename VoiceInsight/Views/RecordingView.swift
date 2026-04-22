import SwiftUI

struct RecordingView: View {
    @EnvironmentObject var audioRecorder: AudioRecorder
    @EnvironmentObject var transcriptionManager: TranscriptionManager
    @EnvironmentObject var aiAnalysisManager: AIAnalysisManager
    @EnvironmentObject var recordingStore: RecordingStore
    @EnvironmentObject var watchConnector: WatchConnector

    @State private var splitRatio: CGFloat = 0.6
    @State private var autoScroll = true
    @State private var showNoAPIKeyBanner = false
    @State private var silenceTimer: Task<Void, Never>? = nil
    @State private var draftRecordingID: UUID? = nil
    @State private var draftTimer: Timer? = nil
    private let silenceTriggerDelay: TimeInterval = 2.0
    private let silenceThreshold: Float = 0.02  // below this = silence

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.bgL0.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Transcription area
                    transcriptionSection
                        .frame(maxHeight: .infinity)

                    // Divider handle
                    dividerHandle

                    // AI Analysis area
                    aiAnalysisSection
                        .frame(maxHeight: .infinity)

                    // Recording controls
                    recordingControls
                        .padding(.bottom, 8)
                }
            }
            .navigationTitle("VoiceInsight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: SettingsView()) {
                        Image(systemName: "gearshape")
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
            }
            .onAppear {
                showNoAPIKeyBanner = !KeychainManager.shared.hasAPIKey()
                setupRecordingCallbacks()
            }
            .onChange(of: audioRecorder.audioLevel) { level in
                guard audioRecorder.state == .recording else { return }
                if level > silenceThreshold {
                    // Voice detected — cancel any pending silence timer
                    silenceTimer?.cancel()
                    silenceTimer = nil
                } else {
                    // Silence — start timer if not already running
                    guard silenceTimer == nil else { return }
                    silenceTimer = Task {
                        try? await Task.sleep(nanoseconds: UInt64(silenceTriggerDelay * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            silenceTimer = nil
                            let full = [transcriptionManager.currentTranscription,
                                        transcriptionManager.liveText]
                                .filter { !$0.isEmpty }.joined(separator: "\n")
                            guard !full.isEmpty else { return }
                            aiAnalysisManager.analyzeOnPause(full)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Transcription Section
    private var transcriptionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform")
                    .foregroundColor(AppTheme.accentBlue)
                Text("实时转录")
                    .font(.headline)
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                if transcriptionManager.isTranscribing {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(AppTheme.accentBlue)
                }
            }
            .padding(.horizontal, AppTheme.contentPadding)
            .padding(.top, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    if transcriptionManager.currentTranscription.isEmpty && transcriptionManager.liveText.isEmpty {
                        Text(audioRecorder.state == .idle ? "点击下方按钮开始录音" : "正在聆听...")
                            .foregroundColor(AppTheme.textPlaceholder)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(transcriptionManager.segments) { segment in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(audioRecorder.formattedTime(segment.timestamp))
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(AppTheme.textSecondary)
                                        .frame(width: 45, alignment: .trailing)

                                    Text(segment.text)
                                        .font(.system(size: 16))
                                        .foregroundColor(AppTheme.textPrimary)
                                        .lineSpacing(8)
                                }
                                .id(segment.id)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .opacity
                                ))
                            }

                            // Live partial text (grayed out, real-time)
                            if !transcriptionManager.liveText.isEmpty {
                                Text(transcriptionManager.liveText)
                                    .font(.system(size: 16))
                                    .foregroundColor(AppTheme.textSecondary)
                                    .padding(.horizontal, AppTheme.contentPadding)
                                    .id("live")
                            }

                            if audioRecorder.state == .recording {
                                Rectangle()
                                    .fill(AppTheme.accentBlue)
                                    .frame(width: 2, height: 16)
                                    .opacity(blinkOpacity)
                                    .id("cursor")
                            }
                        }
                        .padding(.horizontal, AppTheme.contentPadding)
                    }
                }
                .onChange(of: transcriptionManager.segments.count) { _ in
                    if autoScroll, let last = transcriptionManager.segments.last {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }

            }
        }
        .background(AppTheme.bgL1)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius))
        .padding(.horizontal, AppTheme.contentPadding)
        .padding(.top, 8)
    }

    @State private var blinkOpacity: Double = 1.0

    // MARK: - AI Analysis Section
    private var aiAnalysisSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "brain")
                    .foregroundColor(AppTheme.accentBlue)
                Text("AI 分析")
                    .font(.headline)
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                if aiAnalysisManager.isAnalyzing {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(AppTheme.accentBlue)
                }
            }
            .padding(.horizontal, AppTheme.contentPadding)
            .padding(.top, 8)

            if aiAnalysisManager.isAnalyzing && aiAnalysisManager.streamingText.isEmpty {
                // Analyzing but no output yet
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8).tint(AppTheme.accentBlue)
                    Text("正在分析...").foregroundColor(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 20)
            } else if !aiAnalysisManager.streamingText.isEmpty &&
                        aiAnalysisManager.currentAnalysis.keyPoints.isEmpty {
                // Show raw streaming text while parsing
                ScrollView {
                    Text(aiAnalysisManager.streamingText)
                        .font(.system(size: 15))
                        .foregroundColor(AppTheme.textPrimary)
                        .padding(.horizontal, AppTheme.contentPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if !aiAnalysisManager.currentAnalysis.keyPoints.isEmpty ||
                        !aiAnalysisManager.currentAnalysis.pendingItems.isEmpty ||
                        !aiAnalysisManager.currentAnalysis.suggestedActions.isEmpty {
                analysisContent
            } else {
                Text(audioRecorder.state == .recording ? "说话停顿时将自动分析" : "开始录音后将自动分析")
                    .foregroundColor(AppTheme.textPlaceholder)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 20)
            }
        }
        .background(AppTheme.aiBackground)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius))
        .padding(.horizontal, AppTheme.contentPadding)
    }

    private var analysisContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let analysis = aiAnalysisManager.currentAnalysis

                if !analysis.keyPoints.isEmpty {
                    AnalysisSectionView(
                        icon: "💡",
                        title: "关键要点",
                        items: analysis.keyPoints,
                        color: AppTheme.accentBlue
                    )
                }

                if !analysis.pendingItems.isEmpty {
                    AnalysisSectionView(
                        icon: "⚠️",
                        title: "待确认",
                        items: analysis.pendingItems,
                        color: AppTheme.warningYellow
                    )
                }

                if !analysis.suggestedActions.isEmpty {
                    AnalysisSectionView(
                        icon: "📋",
                        title: "建议动作",
                        items: analysis.suggestedActions,
                        color: AppTheme.successGreen
                    )
                }
            }
            .padding(.horizontal, AppTheme.contentPadding)
            .padding(.bottom, 8)
        }
    }

    private var noAPIKeyPlaceholder: some View {
        NavigationLink(destination: SettingsView()) {
            HStack {
                Image(systemName: "key.fill")
                    .foregroundColor(AppTheme.textSecondary)
                Text("配置 API Key 启用 AI 分析 →")
                    .foregroundColor(AppTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 20)
        }
    }

    // MARK: - Divider Handle
    private var dividerHandle: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(AppTheme.textPlaceholder)
            .frame(width: 36, height: 4)
            .padding(.vertical, 6)
    }

    // MARK: - Recording Controls
    private var recordingControls: some View {
        VStack(spacing: 8) {
            // Timer
            if audioRecorder.state != .idle {
                Text(audioRecorder.formattedTime(audioRecorder.currentTime))
                    .font(.system(size: 20, weight: .medium, design: .monospaced))
                    .foregroundColor(AppTheme.textPrimary)
            }

            HStack(spacing: 24) {
                if audioRecorder.state == .recording {
                    // Pause button
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        audioRecorder.pauseRecording()
                        watchConnector.sendStateToWatch()
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.title2)
                            .foregroundColor(AppTheme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(AppTheme.bgL2)
                            .clipShape(Circle())
                    }

                    // Main recording button (stop)
                    Button {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        finishRecording()
                    } label: {
                        recordingButton
                    }

                } else if audioRecorder.state == .paused {
                    // Resume button
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        audioRecorder.resumeRecording()
                        watchConnector.sendStateToWatch()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.title2)
                            .foregroundColor(AppTheme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(AppTheme.warningYellow.opacity(0.3))
                            .clipShape(Circle())
                    }

                    // Stop button
                    Button {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        finishRecording()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.title2)
                            .foregroundColor(AppTheme.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(AppTheme.bgL2)
                            .clipShape(Circle())
                    }
                } else {
                    // Start button
                    Button {
                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                        startRecording()
                    } label: {
                        recordingButton
                    }
                }
            }
        }
        .padding(.vertical, 12)
    }

    private var recordingButton: some View {
        ZStack {
            // Audio level waveform rings
            if audioRecorder.state == .recording {
                let level = CGFloat(min(max(audioRecorder.audioLevel * 8, 0), 1))
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(AppTheme.recordingRed.opacity(0.15 - Double(i) * 0.04))
                        .frame(
                            width: AppTheme.recordButtonSize * (1.2 + CGFloat(i) * 0.18 + level * 0.3),
                            height: AppTheme.recordButtonSize * (1.2 + CGFloat(i) * 0.18 + level * 0.3)
                        )
                        .animation(.easeOut(duration: 0.1), value: audioRecorder.audioLevel)
                }
            }

            Circle()
                .fill(audioRecorder.state == .recording ? AppTheme.recordingRed : AppTheme.bgL2)
                .frame(width: AppTheme.recordButtonSize, height: AppTheme.recordButtonSize)
                .scaleEffect(audioRecorder.state == .recording ? 1.0 + CGFloat(min(audioRecorder.audioLevel * 3, 0.12)) : 1.0)
                .animation(.easeOut(duration: 0.08), value: audioRecorder.audioLevel)

            if audioRecorder.state == .recording {
                Image(systemName: "stop.fill")
                    .font(.title2)
                    .foregroundColor(.white)
            } else {
                Image(systemName: "mic.fill")
                    .font(.title2)
                    .foregroundColor(AppTheme.textPrimary)
            }
        }
    }

    @State private var pulseScale: CGFloat = 1.0

    // MARK: - Actions
    private func setupRecordingCallbacks() {
        // When final AI analysis completes, update the saved recording
        aiAnalysisManager.onFinalAnalysisComplete = { [self] analysis in
            guard let draftID = draftRecordingID ?? recordingStore.recordings.first?.id else { return }
            // Update the most recently completed recording with final analysis
            if let index = recordingStore.recordings.firstIndex(where: { $0.id == draftID }) {
                var updated = recordingStore.recordings[index]
                updated.aiAnalysis = analysis
                // Also update title if it's still a timestamp-based one
                if updated.title.hasPrefix("录音 ") || updated.title == "录音中…" {
                    let summary = analysis.summary
                    if !summary.isEmpty {
                        updated.title = String(summary.prefix(30)) + (summary.count > 30 ? "…" : "")
                    }
                }
                recordingStore.update(updated)
            }
        }

        audioRecorder.onRecordingFinished = { [self] url, duration in
            let capturedTitle = generateTitle()
            let audioFileName = url.lastPathComponent
            draftTimer?.invalidate()
            draftTimer = nil

            // If speaker detection enabled, run full diarization on the complete audio file
            let useDiarization = SettingsManager.shared.speakerDetectionEnabled
            let capturedDraftID = draftRecordingID

            if useDiarization {
                Task {
                    var diarizedText: String? = nil
                    do {
                        let result = try await WhisperService().transcribeWithDiarization(
                            audioURL: url,
                            language: SettingsManager.shared.transcriptionLanguage
                        )
                        if !result.isEmpty { diarizedText = result }
                    } catch {
                        print("[Diarization] failed: \(error), falling back to Apple STT")
                    }

                    await MainActor.run {
                        let finalTranscription = diarizedText ?? self.transcriptionManager.currentTranscription
                        let finalAnalysis = self.aiAnalysisManager.currentAnalysis

                        if let draftID = capturedDraftID {
                            self.recordingStore.markCompleted(
                                id: draftID,
                                title: capturedTitle,
                                transcription: finalTranscription,
                                aiAnalysis: finalAnalysis.keyPoints.isEmpty && finalAnalysis.summary.isEmpty ? nil : finalAnalysis,
                                duration: duration
                            )
                            self.draftRecordingID = nil
                        } else {
                            var recording = Recording(
                                title: capturedTitle,
                                startDate: Date().addingTimeInterval(-duration),
                                duration: duration,
                                transcription: finalTranscription,
                                aiAnalysis: finalAnalysis,
                                audioFileName: audioFileName
                            )
                            self.recordingStore.save(recording)
                        }

                        // Re-run AI analysis with diarized text if we got one
                        if let text = diarizedText, !text.isEmpty {
                            self.aiAnalysisManager.analyzeFinal(text)
                        }
                    }
                }
            } else if let draftID = capturedDraftID {
                // Wait for Gemini chunks to finish, then update draft
                Task {
                    let finalTranscription = await self.transcriptionManager.waitForGeminiAndFinalize()
                    await MainActor.run {
                        let finalAnalysis = self.aiAnalysisManager.currentAnalysis
                        self.recordingStore.markCompleted(
                            id: draftID,
                            title: capturedTitle,
                            transcription: finalTranscription,
                            aiAnalysis: finalAnalysis.keyPoints.isEmpty && finalAnalysis.summary.isEmpty ? nil : finalAnalysis,
                            duration: duration
                        )
                        self.draftRecordingID = nil
                        // Re-run AI analysis with Gemini-accurate text
                        if !finalTranscription.isEmpty {
                            self.aiAnalysisManager.analyzeFinal(finalTranscription)
                        }
                    }
                }
            } else {
                // Fallback: no draft — save immediately with Apple STT, then update with Gemini
                var recording = Recording(
                    title: capturedTitle,
                    startDate: Date().addingTimeInterval(-duration),
                    duration: duration,
                    transcription: transcriptionManager.currentTranscription,
                    aiAnalysis: aiAnalysisManager.currentAnalysis,
                    audioFileName: audioFileName
                )
                recordingStore.save(recording)
                Task {
                    let finalTranscription = await self.transcriptionManager.waitForGeminiAndFinalize()
                    await MainActor.run {
                        let finalAnalysis = self.aiAnalysisManager.currentAnalysis
                        recording.transcription = finalTranscription
                        recording.aiAnalysis = finalAnalysis
                        self.recordingStore.update(recording)
                    }
                }
            }
        }
    }

    private func startRecording() {
        transcriptionManager.reset()
        aiAnalysisManager.reset()
        transcriptionManager.startLiveRecognition()
        audioRecorder.startRecording()

        // Save draft immediately to survive battery/crash
        let draftID = UUID()
        let startDate = Date()
        draftRecordingID = draftID
        // Get actual filename from AudioRecorder (set during startRecording above)
        let audioFileName = audioRecorder.currentFileURL?.lastPathComponent ?? "recording_\(startDate.timeIntervalSince1970).m4a"
        let draft = Recording(
            id: draftID,
            title: "录音中…",
            startDate: startDate,
            duration: 0,
            transcription: "",
            audioFileName: audioFileName,
            isInProgress: true
        )
        recordingStore.saveDraft(draft)

        // Periodically update draft with current transcription + duration
        draftTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [self] _ in
            guard audioRecorder.state == .recording || audioRecorder.state == .paused else { return }
            recordingStore.updateDraft(
                id: draftID,
                transcription: transcriptionManager.currentTranscription,
                duration: audioRecorder.currentTime
            )
        }

        watchConnector.sendStateToWatch()
    }

    private func finishRecording() {
        aiAnalysisManager.stopTimer()
        // Capture full text before stopping (committed + any live partial)
        let committed = transcriptionManager.currentTranscription
        let live = transcriptionManager.liveText
        let fullText = [committed, live].filter { !$0.isEmpty }.joined(separator: "\n")

        transcriptionManager.stopLiveRecognition()
        audioRecorder.stopRecording()

        // Trigger final AI analysis — delay slightly to allow recognition to finalize
        if !fullText.isEmpty {
            aiAnalysisManager.analyzeFinal(fullText)
        } else {
            // Fallback: wait a bit for recognition to finish committing
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let finalText = self.transcriptionManager.currentTranscription
                if !finalText.isEmpty {
                    self.aiAnalysisManager.analyzeFinal(finalText)
                }
            }
        }
        watchConnector.sendStateToWatch()
    }

    private func generateTitle() -> String {
        // Use AI summary if available
        let summary = aiAnalysisManager.currentAnalysis.summary
        if !summary.isEmpty {
            let truncated = String(summary.prefix(30))
            return truncated + (summary.count > 30 ? "…" : "")
        }
        // Fall back to first line of transcription
        let transcription = transcriptionManager.currentTranscription
        if !transcription.isEmpty {
            let firstLine = transcription
                .components(separatedBy: "\n")
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? ""
            let truncated = String(firstLine.prefix(25))
            return truncated.isEmpty ? defaultTitle() : truncated + (firstLine.count > 25 ? "…" : "")
        }
        return defaultTitle()
    }

    private func defaultTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return "录音 \(formatter.string(from: Date()))"
    }
}

// MARK: - Analysis Section Component
struct AnalysisSectionView: View {
    let icon: String
    let title: String
    let items: [String]
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(icon)
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(color)
            }

            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .foregroundColor(color)
                    Text(item)
                        .font(.system(size: 15))
                        .foregroundColor(AppTheme.textPrimary)
                }
            }
        }
    }
}
