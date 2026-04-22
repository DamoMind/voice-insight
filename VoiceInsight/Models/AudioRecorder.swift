import Foundation
import AVFoundation
import Combine

enum RecordingState {
    case idle, recording, paused
}

class AudioRecorder: ObservableObject {
    @Published var state: RecordingState = .idle
    @Published var currentTime: TimeInterval = 0
    @Published var audioLevel: Float = 0
    @Published var currentAudioData: Data?

    private var audioEngine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var timer: Timer?
    private var chunkTimer: Timer?
    private var startTime: Date?
    private var lastLevelUpdate: TimeInterval = 0
    private let levelUpdateInterval: TimeInterval = 0.05 // 20fps max
    private(set) var currentFileURL: URL?
    private var chunkBuffer = Data()
    private let chunkDuration: TimeInterval = 8 // seconds
    private var pendingChunkSamples = [Float]()
    private var pendingChunkSampleRate: Float = 44100

    var onAudioChunkReady: ((Data) -> Void)?
    var onAudioBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onRecordingFinished: ((URL, TimeInterval) -> Void)?

    private var documentsPath: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    init() {
        try? FileManager.default.createDirectory(at: documentsPath, withIntermediateDirectories: true)
    }

    func startRecording() {
        guard state != .recording else { return }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
            try session.setActive(true)
            try session.setActive(true)
        } catch {
            print("Audio session setup failed: \(error)")
            return
        }

        audioEngine = AVAudioEngine()
        guard let audioEngine = audioEngine else { return }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        let fileName = "recording_\(Date().timeIntervalSince1970).m4a"
        currentFileURL = documentsPath.appendingPathComponent(fileName)

        guard let fileURL = currentFileURL else { return }

        do {
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: recordingFormat.sampleRate,
                AVNumberOfChannelsKey: recordingFormat.channelCount,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            audioFile = try AVAudioFile(forWriting: fileURL, settings: settings)
        } catch {
            print("Could not create audio file: \(error)")
            return
        }

        // Track audio chunks for Whisper
        pendingChunkSamples = []
        pendingChunkSampleRate = Float(recordingFormat.sampleRate)
        let chunkSampleCount = Int(recordingFormat.sampleRate * chunkDuration)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self = self, self.state == .recording else { return }

            // Feed to live speech recognizer
            self.onAudioBuffer?(buffer)

            // Write to file
            try? self.audioFile?.write(from: buffer)

            // Calculate audio level
            guard let channelData = buffer.floatChannelData else { return }
            let frames = buffer.frameLength
            var sum: Float = 0
            for i in 0..<Int(frames) {
                sum += abs(channelData[0][i])
            }
            let avg = sum / Float(frames)
            let now = Date().timeIntervalSinceReferenceDate
            if now - self.lastLevelUpdate >= self.levelUpdateInterval {
                self.lastLevelUpdate = now
                DispatchQueue.main.async {
                    self.audioLevel = avg
                }
            }

            // Accumulate chunk samples
            let floatArray = Array(UnsafeBufferPointer(start: channelData[0], count: Int(frames)))
            self.pendingChunkSamples.append(contentsOf: floatArray)

            if self.pendingChunkSamples.count >= chunkSampleCount {
                let chunkData = self.createWAVData(from: Array(self.pendingChunkSamples.prefix(chunkSampleCount)),
                                                    sampleRate: Float(recordingFormat.sampleRate))
                self.pendingChunkSamples.removeFirst(chunkSampleCount)
                DispatchQueue.main.async {
                    self.currentAudioData = chunkData
                    self.onAudioChunkReady?(chunkData)
                }
            }
        }

        do {
            try audioEngine.start()
            state = .recording
            startTime = Date()
            startTimer()
        } catch {
            print("Audio engine start failed: \(error)")
        }
    }

    func pauseRecording() {
        guard state == .recording else { return }
        audioEngine?.pause()
        timer?.invalidate()
        state = .paused
    }

    func resumeRecording() {
        guard state == .paused else { return }
        try? audioEngine?.start()
        state = .recording
        startTimer()
    }

    func stopRecording() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioFile = nil
        timer?.invalidate()

        // Flush remaining audio buffer (< 8s) before finishing
        if pendingChunkSamples.count > Int(pendingChunkSampleRate * 1.0) { // at least 1 second
            let remaining = createWAVData(from: pendingChunkSamples, sampleRate: pendingChunkSampleRate)
            DispatchQueue.main.async {
                self.onAudioChunkReady?(remaining)
            }
        }
        pendingChunkSamples = []

        let duration = currentTime
        if let url = currentFileURL {
            onRecordingFinished?(url, duration)
        }

        state = .idle
        currentTime = 0
        audioLevel = 0
        currentAudioData = nil
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self, let start = self.startTime else { return }
            self.currentTime = Date().timeIntervalSince(start)
        }
    }

    private func createWAVData(from samples: [Float], sampleRate: Float) -> Data {
        let numChannels: Int16 = 1
        let bitsPerSample: Int16 = 16
        let byteRate = Int32(sampleRate) * Int32(numChannels) * Int32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = Int32(samples.count * 2)
        let fileSize = 36 + dataSize

        var data = Data()

        // RIFF header
        data.append(contentsOf: "RIFF".utf8)
        data.append(contentsOf: withUnsafeBytes(of: fileSize.littleEndian) { Array($0) })
        data.append(contentsOf: "WAVE".utf8)

        // fmt chunk
        data.append(contentsOf: "fmt ".utf8)
        data.append(contentsOf: withUnsafeBytes(of: Int32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: Int16(1).littleEndian) { Array($0) }) // PCM
        data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: Int32(sampleRate).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })

        // data chunk
        data.append(contentsOf: "data".utf8)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let intSample = Int16(clamped * Float(Int16.max))
            data.append(contentsOf: withUnsafeBytes(of: intSample.littleEndian) { Array($0) })
        }

        return data
    }

    func formattedTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
