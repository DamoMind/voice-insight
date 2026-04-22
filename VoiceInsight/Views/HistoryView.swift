import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var recordingStore: RecordingStore
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.bgL0.ignoresSafeArea()

                if recordingStore.recordings.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 48))
                            .foregroundColor(AppTheme.textPlaceholder)
                        Text("还没有录音")
                            .foregroundColor(AppTheme.textSecondary)
                    }
                } else {
                    List {
                        ForEach(groupedRecordings.keys.sorted().reversed(), id: \.self) { date in
                            Section(header: Text(sectionTitle(for: date))
                                .foregroundColor(AppTheme.textSecondary)) {
                                ForEach(groupedRecordings[date] ?? []) { recording in
                                    NavigationLink(destination: RecordingDetailView(recording: recording)) {
                                        RecordingRowView(recording: recording)
                                    }
                                    .listRowBackground(AppTheme.bgL1)
                                }
                                .onDelete { offsets in
                                    deleteRecordings(in: date, at: offsets)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("录音历史")
            .searchable(text: $searchText, prompt: "搜索转录内容")
        }
    }

    private var filteredRecordings: [Recording] {
        if searchText.isEmpty {
            return recordingStore.recordings
        }
        return recordingStore.recordings.filter {
            $0.transcription.localizedCaseInsensitiveContains(searchText) ||
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            ($0.aiAnalysis?.summary.localizedCaseInsensitiveContains(searchText) ?? false) ||
            ($0.aiAnalysis?.keyPoints.joined(separator: " ").localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var groupedRecordings: [Date: [Recording]] {
        Dictionary(grouping: filteredRecordings) { recording in
            Calendar.current.startOfDay(for: recording.startDate)
        }
    }

    private func sectionTitle(for date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "今天" }
        if Calendar.current.isDateInYesterday(date) { return "昨天" }
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    private func deleteRecordings(in date: Date, at offsets: IndexSet) {
        guard let recordings = groupedRecordings[date] else { return }
        for offset in offsets {
            if let index = recordingStore.recordings.firstIndex(where: { $0.id == recordings[offset].id }) {
                recordingStore.delete(at: IndexSet(integer: index))
            }
        }
    }
}

struct RecordingRowView: View {
    let recording: Recording

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(recording.title.isEmpty ? "未命名录音" : recording.title)
                .font(.headline)
                .foregroundColor(AppTheme.textPrimary)

            HStack(spacing: 8) {
                Text(timeString)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(AppTheme.textSecondary)

                Text("·")
                    .foregroundColor(AppTheme.textPlaceholder)

                Text(durationString)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(AppTheme.textSecondary)

                if recording.isInProgress {
                    Text("·")
                        .foregroundColor(AppTheme.textPlaceholder)
                    Text("已中断")
                        .font(.caption)
                        .foregroundColor(.orange)
                } else if let analysis = recording.aiAnalysis {
                    Text("·")
                        .foregroundColor(AppTheme.textPlaceholder)
                    Text("\(analysis.keyPoints.count) 要点")
                        .font(.caption)
                        .foregroundColor(AppTheme.accentBlue)
                } else if recording.transcription.isEmpty {
                    Text("·")
                        .foregroundColor(AppTheme.textPlaceholder)
                    Text("待转录")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var timeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: recording.startDate)
    }

    private var durationString: String {
        let minutes = Int(recording.duration) / 60
        let seconds = Int(recording.duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
