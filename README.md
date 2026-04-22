# VoiceInsight

iPhone + Apple Watch 实时录音 · AI 分析应用

## 功能

- 🎙️ **实时录音** — AVAudioEngine 持续录音，20秒分片
- 📝 **实时转录** — OpenAI Whisper API 语音转文字
- 🧠 **AI 分析** — GPT-4o/Claude 流式分析，提取关键要点、待确认事项、建议动作
- ⌚ **Watch 控制** — Apple Watch 一键开始/停止录音
- 🔐 **安全存储** — API Key 使用 Keychain 加密存储
- 🌙 **暗色主题** — 精心设计的暗色 UI

## 环境要求

- macOS 14+ (Sonoma)
- Xcode 15+
- iOS 17+ 设备
- watchOS 10+ Apple Watch（可选）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)（自动安装）

## 快速开始

### 1. 生成 Xcode 项目

```bash
chmod +x generate-project.sh
./generate-project.sh
```

### 2. 配置签名

1. 打开 `VoiceInsight.xcodeproj`
2. 选择 VoiceInsight target → Signing & Capabilities
3. 选择你的 Development Team
4. 对 VoiceInsightWatch target 重复上述步骤

### 3. 编译运行

1. 连接 iPhone（USB 或无线）
2. 选择设备 → Build & Run (⌘R)
3. Watch app 会自动安装到配对的 Apple Watch

### 4. 配置 API Keys

1. Copy `VoiceInsight/Resources/Secrets.example.plist` to `VoiceInsight/Resources/Secrets.plist`
2. Fill in your API keys (Azure, Vertex, etc.)
3. Or configure in-app: 设置 tab → 选择 Provider → 粘贴 API Key

## 项目结构

```
VoiceInsight/
├── VoiceInsightApp.swift          # App 入口
├── Theme/AppTheme.swift           # 色彩系统 & 视觉常量
├── Models/
│   ├── Recording.swift            # 录音数据模型
│   ├── AudioRecorder.swift        # AVAudioEngine 录音引擎
│   ├── TranscriptionManager.swift # Whisper 转录管理
│   ├── AIAnalysisManager.swift    # AI 分析管理（流式）
│   └── RecordingStore.swift       # 录音持久化存储
├── Services/
│   ├── WhisperService.swift       # Whisper API 封装
│   ├── LLMService.swift           # GPT/Claude 流式 API
│   ├── WatchConnector.swift       # WatchConnectivity
│   ├── KeychainManager.swift      # Keychain 存储
│   └── SettingsManager.swift      # 用户设置
└── Views/
    ├── MainTabView.swift          # Tab 导航
    ├── RecordingView.swift        # 主录音界面
    ├── HistoryView.swift          # 录音历史
    ├── RecordingDetailView.swift  # 录音详情（摘要/转录/分析）
    └── SettingsView.swift         # 设置页面

VoiceInsightWatch/
├── VoiceInsightWatchApp.swift     # Watch App 入口
├── WatchViewModel.swift           # Watch 状态管理 + 录音
└── WatchContentView.swift         # Watch UI
```

## 技术细节

### 录音分片
- AVAudioEngine 实时录音
- 每 20 秒生成 WAV 数据块
- 发送到 Whisper API 转录
- Watch 录音同步传输到 iPhone 处理

### AI 分析
- 每 15 秒或累积足够文字时触发
- 支持 OpenAI GPT-4o 和 Claude 流式 API
- 自动解析关键要点、待确认事项、建议动作

### 安全
- API Key 存储在 iOS Keychain
- 不使用 UserDefaults 存储敏感信息
- 所有 API 调用使用 HTTPS

## Privacy

- All processing uses your own API keys — no data sent to third parties
- API keys stored in iOS Keychain
- Audio recordings stored locally on device
- No analytics, no tracking, no telemetry

## License

MIT
