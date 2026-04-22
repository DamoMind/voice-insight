# VoiceInsight - iOS/watchOS App

## 需求
一个 iPhone + Apple Watch 录音应用，核心功能：
1. Apple Watch 一键开始/停止录音（Watch complication）
2. iPhone 主界面显示实时转录文字 + AI 分析建议
3. 持续录音（会议/对话场景），每 15-30 秒切片发送转录
4. 转录结果累积后发给 LLM 做实时分析

## 技术架构
- **语言**: Swift / SwiftUI
- **最低版本**: iOS 17, watchOS 10
- **转录**: OpenAI Whisper API（用户自己的 API key）
- **AI 分析**: OpenAI GPT-4o API（用户自己的 API key）
- **音频**: AVAudioEngine 实时录音，分段上传
- **通信**: Watch ↔ iPhone 用 WatchConnectivity

## 项目结构
```
VoiceInsight/
├── VoiceInsight.xcodeproj/
├── VoiceInsight/              # iPhone app
│   ├── VoiceInsightApp.swift
│   ├── Views/
│   │   ├── ContentView.swift      # 主界面：转录 + AI 分析
│   │   ├── SettingsView.swift     # API key 设置
│   │   └── RecordingView.swift    # 录音控制 + 实时显示
│   ├── Models/
│   │   ├── TranscriptionManager.swift  # Whisper API 调用
│   │   ├── AIAnalysisManager.swift     # GPT 分析调用
│   │   └── AudioRecorder.swift         # AVAudioEngine 录音
│   ├── Services/
│   │   ├── WhisperService.swift        # Whisper API 封装
│   │   ├── LLMService.swift            # LLM API 封装（支持 OpenAI/Claude）
│   │   └── WatchConnector.swift        # Watch 通信
│   └── Info.plist
├── VoiceInsightWatch/         # Watch app
│   ├── VoiceInsightWatchApp.swift
│   ├── ContentView.swift          # 一键录音界面
│   └── ComplicationProvider.swift # 表盘快捷方式
└── README.md
```

## 关键实现细节

### 录音分片
- 用 AVAudioEngine 持续录音
- 每 20 秒切一片，发送到 Whisper API 转录
- 转录结果追加到全文
- 支持后台录音（需要 Background Modes: Audio）

### AI 分析
- 每累积 ~200 字或 60 秒，把当前全文发给 LLM
- Prompt: "你正在实时分析一段对话。请给出：1) 关键要点 2) 建议的回应/行动 3) 值得注意的信息"
- 流式返回，实时显示在 UI 上

### Watch 交互
- Watch 上只有一个大按钮：开始/停止录音
- 录音实际在 iPhone 上进行（Watch 发指令）
- Watch 上也显示简要的 AI 分析摘要

### Settings
- API Key 存储在 Keychain
- 支持选择 API provider（OpenAI / Claude）
- 支持选择 Whisper model（whisper-1）

## 不做的
- 不做 App Store 发布（sideload 到自己设备）
- 不做用户注册/后端服务器
- 不做录音文件管理（简单本地存储即可）
- 不做多语言 UI（中文为主）

## 编译部署
用户会在自己的 MacBook 上用 Xcode 打开 .xcodeproj 编译，通过 USB 或无线部署到 iPhone + Apple Watch。
