import Foundation

class SettingsManager {
    static let shared = SettingsManager()
    private init() {}

    private let defaults = UserDefaults.standard

    var apiProvider: APIProvider {
        get {
            guard let raw = defaults.string(forKey: "apiProvider"),
                  let provider = APIProvider(rawValue: raw) else { return .openai }
            return provider
        }
        set { defaults.set(newValue.rawValue, forKey: "apiProvider") }
    }

    var customEndpoint: String? {
        get { defaults.string(forKey: "customEndpoint") }
        set { defaults.set(newValue, forKey: "customEndpoint") }
    }

    var selectedModel: String? {
        get { defaults.string(forKey: "selectedModel") }
        set { defaults.set(newValue, forKey: "selectedModel") }
    }

    var azureEndpoint: String? {
        get { defaults.string(forKey: "azureEndpoint") }
        set { defaults.set(newValue, forKey: "azureEndpoint") }
    }

    var vertexEndpoint: String? {
        get { defaults.string(forKey: "vertexEndpoint") }
        set {
            defaults.set(newValue, forKey: "vertexEndpoint")
            // Keep azureEndpoint in sync for legacy reads
            if let v = newValue { defaults.set(v, forKey: "azureEndpoint") }
        }
    }

    // Per-provider API keys stored in UserDefaults (non-sensitive display copy; real key in Keychain)
    func apiKey(for provider: APIProvider) -> String? {
        defaults.string(forKey: "apiKey_\(provider.rawValue)")
    }

    func setApiKey(_ key: String?, for provider: APIProvider) {
        defaults.set(key, forKey: "apiKey_\(provider.rawValue)")
    }

    /// Returns the effective API key for a given provider (user-set or builtin fallback)
    func effectiveApiKey(for provider: APIProvider) -> String {
        let userKey = apiKey(for: provider) ?? ""
        if !userKey.isEmpty { return userKey }
        switch provider {
        case .azure:   return SecretsLoader.shared.azureAPIKey
        case .vertex:  return SecretsLoader.shared.vertexAPIKey
        default:       return KeychainManager.shared.getAPIKey() ?? ""
        }
    }

    /// Returns the effective endpoint for a given provider
    /// Note: both Azure and Vertex endpoints are stored in azureEndpoint (SettingsView behavior)
    func effectiveEndpoint(for provider: APIProvider) -> String {
        switch provider {
        case .azure:
            return azureEndpoint ?? SecretsLoader.shared.azureEndpoint
        case .vertex:
            return vertexEndpoint ?? azureEndpoint ?? SecretsLoader.shared.vertexEndpoint
        case .custom:
            return customEndpoint ?? "https://api.openai.com/v1"
        default:
            return ""
        }
    }

    var transcriptionLanguage: String {
        get { defaults.string(forKey: "transcriptionLanguage") ?? "auto" }
        set { defaults.set(newValue, forKey: "transcriptionLanguage") }
    }

    var speakerDetectionEnabled: Bool {
        get { defaults.bool(forKey: "speakerDetection") }
        set { defaults.set(newValue, forKey: "speakerDetection") }
    }

    var storageLocation: String {
        get { defaults.string(forKey: "storageLocation") ?? "local" }
        set { defaults.set(newValue, forKey: "storageLocation") }
    }
}
