import SwiftUI

@main
struct VoiceInsightApp: App {
    @StateObject private var audioRecorder = AudioRecorder()
    @StateObject private var transcriptionManager = TranscriptionManager()
    @StateObject private var aiAnalysisManager = AIAnalysisManager()
    @StateObject private var watchConnector = WatchConnector()
    @StateObject private var recordingStore = RecordingStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(audioRecorder)
                .environmentObject(transcriptionManager)
                .environmentObject(aiAnalysisManager)
                .environmentObject(watchConnector)
                .environmentObject(recordingStore)
                .preferredColorScheme(.dark)
                .onAppear {
                    watchConnector.audioRecorder = audioRecorder
                    transcriptionManager.audioRecorder = audioRecorder
                    aiAnalysisManager.transcriptionManager = transcriptionManager
                }
        }
    }
}
