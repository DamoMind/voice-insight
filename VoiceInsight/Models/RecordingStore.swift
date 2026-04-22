import Foundation

class RecordingStore: ObservableObject {
    @Published var recordings: [Recording] = []

    private let storageKey = "saved_recordings"

    private var storageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("recordings.json")
    }

    init() {
        load()
        recoverInProgressRecordings()
    }

    func save(_ recording: Recording) {
        recordings.insert(recording, at: 0)
        persist()
    }

    func delete(at offsets: IndexSet) {
        // Delete audio files
        for index in offsets {
            let recording = recordings[index]
            let audioURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Recordings")
                .appendingPathComponent(recording.audioFileName)
            try? FileManager.default.removeItem(at: audioURL)
        }
        recordings.remove(atOffsets: offsets)
        persist()
    }

    func update(_ recording: Recording) {
        if let index = recordings.firstIndex(where: { $0.id == recording.id }) {
            recordings[index] = recording
            persist()
        }
    }

    private let persistQueue = DispatchQueue(label: "com.voiceinsight.store", qos: .utility)

    private func persist() {
        let snapshot = recordings
        let url = storageURL
        persistQueue.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: url, options: .atomic)
            } catch {
                print("Failed to save recordings: \(error)")
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else { return }
        // Try normal decode first
        if let decoded = try? JSONDecoder().decode([Recording].self, from: data) {
            recordings = decoded
            return
        }
        // Fallback: decode each item individually, skip broken ones
        if let rawArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            recordings = rawArray.compactMap { dict in
                guard let itemData = try? JSONSerialization.data(withJSONObject: dict),
                      let recording = try? JSONDecoder().decode(Recording.self, from: itemData) else {
                    // Manual fallback for old format missing isInProgress
                    var mutableDict = dict
                    mutableDict["isInProgress"] = false
                    guard let fixedData = try? JSONSerialization.data(withJSONObject: mutableDict),
                          let recording = try? JSONDecoder().decode(Recording.self, from: fixedData) else {
                        return nil
                    }
                    return recording
                }
                return recording
            }
            // Re-persist with fixed format
            if !recordings.isEmpty { persist() }
        }
    }

    func totalStorageSize() -> String {
        let recordingsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings")
        guard let files = try? FileManager.default.contentsOfDirectory(at: recordingsDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 MB"
        }
        var total: Int64 = 0
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            total += Int64(size)
        }
        let mb = Double(total) / 1_048_576.0
        if mb > 1024 {
            return String(format: "%.1f GB", mb / 1024)
        }
        return String(format: "%.1f MB", mb)
    }

    /// Save a draft recording when recording starts (crash protection)
    func saveDraft(_ recording: Recording) {
        recordings.insert(recording, at: 0)
        persist()
    }

    /// Update a draft recording with current state during recording
    func updateDraft(id: UUID, transcription: String, duration: TimeInterval) {
        guard let index = recordings.firstIndex(where: { $0.id == id }) else { return }
        recordings[index].transcription = transcription
        recordings[index].duration = duration
        persist()
    }

    /// Mark a recording as completed (no longer in progress)
    func markCompleted(id: UUID, title: String, transcription: String, aiAnalysis: AIAnalysis?, duration: TimeInterval) {
        guard let index = recordings.firstIndex(where: { $0.id == id }) else { return }
        recordings[index].isInProgress = false
        recordings[index].title = title
        recordings[index].transcription = transcription
        recordings[index].aiAnalysis = aiAnalysis
        recordings[index].duration = duration
        persist()
    }

    /// On app launch: recover any interrupted recordings
    private func recoverInProgressRecordings() {
        let audioDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings")
        var changed = false
        for i in recordings.indices where recordings[i].isInProgress {
            let audioURL = audioDir.appendingPathComponent(recordings[i].audioFileName)
            if FileManager.default.fileExists(atPath: audioURL.path) {
                // Audio file exists — estimate duration from file attributes
                if let attrs = try? FileManager.default.attributesOfItem(atPath: audioURL.path),
                   let fileSize = attrs[.size] as? Int64, fileSize > 0 {
                    // Mark recovered, keep whatever transcription was saved
                    recordings[i].isInProgress = false
                    recordings[i].title = recordings[i].title.isEmpty ? "（中断录音）" : recordings[i].title + "（中断）"
                    changed = true
                }
            } else {
                // No audio file, remove the orphan
                recordings.remove(at: i)
                changed = true
                break
            }
        }
        if changed { persist() }
    }

    func clearOldRecordings(olderThan days: Int = 30) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let old = recordings.filter { $0.startDate < cutoff }
        for recording in old {
            let audioURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Recordings")
                .appendingPathComponent(recording.audioFileName)
            try? FileManager.default.removeItem(at: audioURL)
        }
        recordings.removeAll { $0.startDate < cutoff }
        persist()
    }
}
