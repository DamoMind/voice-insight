import SwiftUI

struct SettingsView: View {
    @State private var selectedModelId: String = SettingsManager.shared.selectedModel ?? allAvailableModels[0].id
    @State private var selectedLanguage: String = SettingsManager.shared.transcriptionLanguage
    @State private var speakerDetection: Bool = SettingsManager.shared.speakerDetectionEnabled
    @State private var llmTestState: ValidationState = .none
    @State private var showClearConfirm = false

    // Derived: which provider does the selected model belong to?
    private var selectedModelOption: ModelOption {
        allAvailableModels.first { $0.id == selectedModelId } ?? allAvailableModels[0]
    }

    @EnvironmentObject var recordingStore: RecordingStore

    enum ValidationState {
        case none, validating, success, failure
    }

    let languages = [
        ("auto", "自动检测"),
        ("zh", "中文"),
        ("en", "English"),
        ("ja", "日本語"),
        ("ko", "한국어"),
        ("fr", "Français"),
        ("de", "Deutsch"),
        ("es", "Español")
    ]

    var body: some View {
        ZStack {
            AppTheme.bgL0.ignoresSafeArea()

            List {
                // AI Service Section - model only, provider auto-routed
                Section {
                    // Flat model picker - automatically routes to correct provider
                    HStack {
                        Text("模型")
                            .foregroundColor(AppTheme.textPrimary)
                        Spacer()
                        Picker("", selection: $selectedModelId) {
                            ForEach(allAvailableModels) { model in
                                Text(model.name).tag(model.id)
                            }
                        }
                        .onChange(of: selectedModelId) { newId in
                            // Auto-route provider based on model selection
                            if let option = allAvailableModels.first(where: { $0.id == newId }) {
                                SettingsManager.shared.selectedModel = newId
                                SettingsManager.shared.apiProvider = option.provider
                            }
                        }
                    }
                    .listRowBackground(AppTheme.bgL1)

                    // Show which provider will be used (read-only info)
                    HStack {
                        Text("路由至")
                            .foregroundColor(AppTheme.textSecondary)
                            .font(.caption)
                        Spacer()
                        Text(selectedModelOption.provider.rawValue)
                            .foregroundColor(AppTheme.textSecondary)
                            .font(.caption)
                    }
                    .listRowBackground(AppTheme.bgL1)

                    // Test connection button
                    HStack {
                        Button(action: testLLMConnection) {
                            HStack {
                                Text("测试连接")
                                    .foregroundColor(AppTheme.accentBlue)
                                Spacer()
                                switch llmTestState {
                                case .none: EmptyView()
                                case .validating: ProgressView().scaleEffect(0.8)
                                case .success:
                                    HStack(spacing: 4) {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                        Text("连接正常").foregroundColor(.green).font(.caption)
                                    }
                                case .failure:
                                    HStack(spacing: 4) {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                                        Text("连接失败").foregroundColor(.red).font(.caption)
                                    }
                                }
                            }
                        }
                    }
                    .listRowBackground(AppTheme.bgL1)

                } header: {
                    Text("AI 服务")
                        .foregroundColor(AppTheme.textSecondary)
                }

                // Transcription Section
                Section {
                    Picker("语言", selection: $selectedLanguage) {
                        ForEach(languages, id: \.0) { code, name in
                            Text(name).tag(code)
                        }
                    }
                    .foregroundColor(AppTheme.textPrimary)
                    .onChange(of: selectedLanguage) { newValue in
                        SettingsManager.shared.transcriptionLanguage = newValue
                    }
                    .listRowBackground(AppTheme.bgL1)

                    Toggle("说话人识别", isOn: $speakerDetection)
                        .foregroundColor(AppTheme.textPrimary)
                        .tint(AppTheme.accentBlue)
                        .onChange(of: speakerDetection) { newValue in
                            SettingsManager.shared.speakerDetectionEnabled = newValue
                        }
                        .listRowBackground(AppTheme.bgL1)
                } header: {
                    Text("转录")
                        .foregroundColor(AppTheme.textSecondary)
                }

                // Storage Section
                Section {
                    HStack {
                        Text("已用空间")
                            .foregroundColor(AppTheme.textPrimary)
                        Spacer()
                        Text(recordingStore.totalStorageSize())
                            .foregroundColor(AppTheme.textSecondary)
                    }
                    .listRowBackground(AppTheme.bgL1)

                    Button("清理旧录音（30天前）") {
                        showClearConfirm = true
                    }
                    .foregroundColor(AppTheme.recordingRed)
                    .listRowBackground(AppTheme.bgL1)
                    .alert("确认清理", isPresented: $showClearConfirm) {
                        Button("取消", role: .cancel) {}
                        Button("清理", role: .destructive) {
                            recordingStore.clearOldRecordings()
                        }
                    } message: {
                        Text("将删除30天前的所有录音，此操作不可撤销。")
                    }
                } header: {
                    Text("存储")
                        .foregroundColor(AppTheme.textSecondary)
                }

                // About Section
                Section {
                    HStack {
                        Text("版本")
                            .foregroundColor(AppTheme.textPrimary)
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(AppTheme.textSecondary)
                    }
                    .listRowBackground(AppTheme.bgL1)
                } header: {
                    Text("关于")
                        .foregroundColor(AppTheme.textSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func testLLMConnection() {
        llmTestState = .validating
        let option = selectedModelOption

        Task {
            do {
                let result = try await pingModel(option)
                await MainActor.run { llmTestState = result ? .success : .failure }
            } catch {
                await MainActor.run { llmTestState = .failure }
            }
        }
    }

    private func pingModel(_ option: ModelOption) async throws -> Bool {
        var urlStr: String
        var headers: [String: String] = ["Content-Type": "application/json"]
        let body: [String: Any] = ["model": option.id,
                                   "messages": [["role": "user", "content": "hi"]],
                                   "max_tokens": 5]

        switch option.provider {
        case .vertex:
            urlStr = "\(SecretsLoader.shared.vertexEndpoint)/chat/completions"
            headers["Authorization"] = "Bearer \(SecretsLoader.shared.vertexAPIKey)"
        case .azure:
            let model = option.id  // e.g. "gpt-4.1"
            urlStr = "\(SecretsLoader.shared.azureEndpoint)/openai/deployments/\(model)/chat/completions?api-version=2024-02-15-preview"
            headers["api-key"] = SecretsLoader.shared.azureAPIKey
        default:
            return false
        }

        guard let url = URL(string: urlStr) else { return false }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (_, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return code >= 200 && code < 300
    }
}
