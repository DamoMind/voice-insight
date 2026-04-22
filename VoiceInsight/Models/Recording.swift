import Foundation

struct Recording: Identifiable, Codable {
    let id: UUID
    var title: String
    let startDate: Date
    var duration: TimeInterval
    var transcription: String
    var aiAnalysis: AIAnalysis?
    var audioFileName: String
    var isInProgress: Bool

    init(id: UUID = UUID(), title: String = "", startDate: Date = Date(), duration: TimeInterval = 0, transcription: String = "", aiAnalysis: AIAnalysis? = nil, audioFileName: String = "", isInProgress: Bool = false) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.duration = duration
        self.transcription = transcription
        self.aiAnalysis = aiAnalysis
        self.audioFileName = audioFileName
        self.isInProgress = isInProgress
    }
}

struct AIAnalysis: Codable {
    var keyPoints: [String]
    var pendingItems: [String]
    var suggestedActions: [String]
    var summary: String

    init(keyPoints: [String] = [], pendingItems: [String] = [], suggestedActions: [String] = [], summary: String = "") {
        self.keyPoints = keyPoints
        self.pendingItems = pendingItems
        self.suggestedActions = suggestedActions
        self.summary = summary
    }
}

struct TranscriptionSegment: Identifiable, Codable {
    let id: UUID
    let timestamp: TimeInterval
    let text: String

    init(id: UUID = UUID(), timestamp: TimeInterval, text: String) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
    }
}
