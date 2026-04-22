import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject var viewModel: WatchViewModel

    var body: some View {
        switch viewModel.recordingState {
        case .idle:
            idleView
        case .recording:
            recordingView
        case .paused:
            pausedView
        case .finished:
            finishedView
        }
    }

    // MARK: - Idle
    private var idleView: some View {
        VStack(spacing: 16) {
            Spacer()

            Button {
                viewModel.startRecording()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.white)
                    Text("开始录音")
                        .font(.system(.body, design: .rounded).bold())
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .background(Color(hex: "1A1A1E"))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Spacer()
        }
        .padding(8)
    }

    // MARK: - Recording
    private var recordingView: some View {
        VStack(spacing: 12) {
            // Pulsing red dot + timer
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulseScale)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                            pulseScale = 1.3
                        }
                    }

                Text(viewModel.formattedTime())
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
            }

            // Audio level bars
            audioLevelBars

            // Controls
            HStack(spacing: 20) {
                Button {
                    viewModel.pauseRecording()
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.gray.opacity(0.3))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.stopRecording()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.red.opacity(0.3))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
    }

    @State private var pulseScale: CGFloat = 1.0

    // MARK: - Paused
    private var pausedView: some View {
        VStack(spacing: 12) {
            Text("已暂停")
                .font(.headline)
                .foregroundColor(.yellow)

            Text(viewModel.formattedTime())
                .font(.system(size: 20, weight: .medium, design: .rounded))
                .foregroundColor(.white)

            HStack(spacing: 20) {
                Button {
                    viewModel.resumeRecording()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.green.opacity(0.3))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.stopRecording()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.red.opacity(0.3))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
    }

    // MARK: - Finished
    private var finishedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 32))
                .foregroundColor(.green)

            Text("已保存")
                .font(.headline)
                .foregroundColor(.white)

            Text(viewModel.formattedTime())
                .font(.system(.body, design: .monospaced))
                .foregroundColor(.gray)

            if !viewModel.analysisSummary.isEmpty {
                Text(viewModel.analysisSummary)
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(3)
            }

            Button("新录音") {
                viewModel.newRecording()
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "0A84FF"))
        }
        .padding(8)
    }

    // MARK: - Audio Level Bars
    private var audioLevelBars: some View {
        HStack(spacing: 3) {
            ForEach(0..<10, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(barColor(for: i))
                    .frame(width: 8, height: barHeight(for: i))
            }
        }
        .frame(height: 30)
        .animation(.easeOut(duration: 0.1), value: viewModel.audioLevel)
    }

    private func barHeight(for index: Int) -> CGFloat {
        let threshold = Float(index) * 0.05
        let level = min(viewModel.audioLevel * 10, 0.5) // Normalize
        return level > threshold ? CGFloat(8 + (level - threshold) * 44) : 4
    }

    private func barColor(for index: Int) -> Color {
        index < 7 ? .green : (index < 9 ? .yellow : .red)
    }
}

// Watch-side Color hex extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8) & 0xFF) / 255
        let b = Double(int & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
