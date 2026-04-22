import SwiftUI

@main
struct VoiceInsightWatchApp: App {
    @StateObject private var watchViewModel = WatchViewModel()

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(watchViewModel)
        }
    }
}
