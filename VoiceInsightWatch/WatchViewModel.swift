import Foundation
import WatchConnectivity
import AVFoundation
#if canImport(WatchKit)
import WatchKit
#endif

enum WatchRecordingState {
    case idle, recording, paused, finished
}

@MainActor
class WatchViewModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var recordingState: WatchRecordingState = .idle
    @Published var currentTime: TimeInterval = 0
    @Published var audioLevel: Float = 0
    @Published var analysisSummary: String = ""
    @Published var keyPointCount: Int = 0

    private var timer: Timer?
    private var startTime: Date?
    private var audioEngine: AVAudioEngine?
    private var isSessionActive = false

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    // MARK: - Recording Control
    func startRecording() {
        // Try to start on iPhone first
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(["type": "startRecording"], replyHandler: nil)
        }

        // Also start local recording on Watch for audio capture
        startLocalRecording()

        recordingState = .recording
        startTime = Date()
        startTimer()
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.start)
        #endif
    }

    func pauseRecording() {
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(["type": "pauseRecording"], replyHandler: nil)
        }
        audioEngine?.pause()
        timer?.invalidate()
        recordingState = .paused
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.click)
        #endif
    }

    func resumeRecording() {
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(["type": "resumeRecording"], replyHandler: nil)
        }
        try? audioEngine?.start()
        startTimer()
        recordingState = .recording
    }

    func stopRecording() {
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(["type": "stopRecording"], replyHandler: nil)
        }
        stopLocalRecording()
        timer?.invalidate()
        recordingState = .finished
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.success)
        #endif
    }

    func newRecording() {
        recordingState = .idle
        currentTime = 0
        audioLevel = 0
        analysisSummary = ""
        keyPointCount = 0
    }

    // MARK: - Local Audio
    private func startLocalRecording() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
        } catch {
            print("Watch audio session error: \(error)")
            return
        }

        audioEngine = AVAudioEngine()
        guard let audioEngine = audioEngine else { return }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        var sampleBuffer = [Float]()
        let chunkSampleCount = Int(format.sampleRate * 20) // 20 second chunks

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self = self else { return }

            // Audio level
            if let channelData = buffer.floatChannelData {
                let frames = buffer.frameLength
                var sum: Float = 0
                for i in 0..<Int(frames) {
                    sum += abs(channelData[0][i])
                }
                let level = sum / Float(frames)
                Task { @MainActor [weak self] in self?.audioLevel = level }

                // Accumulate and send chunks to iPhone
                let floatArray = Array(UnsafeBufferPointer(start: channelData[0], count: Int(frames)))
                sampleBuffer.append(contentsOf: floatArray)

                if sampleBuffer.count >= chunkSampleCount {
                    let chunk = Array(sampleBuffer.prefix(chunkSampleCount))
                    sampleBuffer.removeFirst(chunkSampleCount)
                    self.sendAudioChunk(chunk, sampleRate: Float(format.sampleRate))
                }
            }
        }

        do {
            try audioEngine.start()
        } catch {
            print("Watch audio engine error: \(error)")
        }
    }

    private func stopLocalRecording() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
    }

    private func sendAudioChunk(_ samples: [Float], sampleRate: Float) {
        guard WCSession.default.isReachable else { return }

        // Convert to 16-bit PCM WAV data
        var data = Data()
        let numChannels: Int16 = 1
        let bitsPerSample: Int16 = 16
        let byteRate = Int32(sampleRate) * Int32(numChannels) * Int32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = Int32(samples.count * 2)
        let fileSize = 36 + dataSize

        data.append(contentsOf: "RIFF".utf8)
        data.append(contentsOf: withUnsafeBytes(of: fileSize.littleEndian) { Array($0) })
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(contentsOf: withUnsafeBytes(of: Int32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: Int16(1).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: Int32(sampleRate).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        data.append(contentsOf: "data".utf8)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let intSample = Int16(clamped * Float(Int16.max))
            data.append(contentsOf: withUnsafeBytes(of: intSample.littleEndian) { Array($0) })
        }

        WCSession.default.sendMessageData(data, replyHandler: nil)
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self, let start = self.startTime else { return }
            self.currentTime = Date().timeIntervalSince(start)
        }
    }

    // MARK: - WCSessionDelegate
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let active = activationState == .activated
        Task { @MainActor in self.isSessionActive = active }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let type = message["type"] as? String else { return }
        Task { @MainActor in
            switch type {
            case "stateUpdate":
                if let state = message["state"] as? String {
                    switch state {
                    case "recording": self.recordingState = .recording
                    case "paused": self.recordingState = .paused
                    case "idle": self.recordingState = .idle
                    default: break
                    }
                }
                if let time = message["time"] as? TimeInterval {
                    self.currentTime = time
                }
            case "analysisSummary":
                if let summary = message["summary"] as? String {
                    self.analysisSummary = summary
                }
            default:
                break
            }
        }
    }

    func formattedTime() -> String {
        let m = Int(currentTime) / 60
        let s = Int(currentTime) % 60
        return String(format: "%02d:%02d", m, s)
    }
}
