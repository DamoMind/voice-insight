import Foundation
import WatchConnectivity
import Combine

class WatchConnector: NSObject, ObservableObject, WCSessionDelegate {
    @Published var isWatchReachable = false
    @Published var watchRecordingState: RecordingState = .idle

    weak var audioRecorder: AudioRecorder?

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    // MARK: - Send to Watch
    func sendStateToWatch() {
        guard WCSession.default.isReachable else { return }

        let state: String
        switch audioRecorder?.state {
        case .recording: state = "recording"
        case .paused: state = "paused"
        default: state = "idle"
        }

        let message: [String: Any] = [
            "type": "stateUpdate",
            "state": state,
            "time": audioRecorder?.currentTime ?? 0
        ]
        WCSession.default.sendMessage(message, replyHandler: nil)
    }

    func sendAnalysisSummary(_ summary: String) {
        guard WCSession.default.isReachable else { return }
        let message: [String: Any] = [
            "type": "analysisSummary",
            "summary": summary
        ]
        WCSession.default.sendMessage(message, replyHandler: nil)
    }

    // MARK: - WCSessionDelegate
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isWatchReachable = session.isReachable
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let type = message["type"] as? String else { return }

        DispatchQueue.main.async {
            switch type {
            case "startRecording":
                self.audioRecorder?.startRecording()
                self.sendStateToWatch()
            case "pauseRecording":
                self.audioRecorder?.pauseRecording()
                self.sendStateToWatch()
            case "resumeRecording":
                self.audioRecorder?.resumeRecording()
                self.sendStateToWatch()
            case "stopRecording":
                self.audioRecorder?.stopRecording()
                self.sendStateToWatch()
            default:
                break
            }
        }
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        // Handle audio data from watch
        DispatchQueue.main.async {
            self.audioRecorder?.onAudioChunkReady?(messageData)
        }
    }
}
