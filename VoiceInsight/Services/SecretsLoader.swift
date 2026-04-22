import Foundation

/// Loads API keys and endpoints from Secrets.plist (gitignored)
struct SecretsLoader {
    static let shared = SecretsLoader()
    
    private let secrets: [String: String]
    
    init() {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else {
            print("⚠️ Secrets.plist not found. Copy Secrets.example.plist to Secrets.plist and fill in your API keys.")
            secrets = [:]
            return
        }
        secrets = dict
    }
    
    var azureAPIKey: String { secrets["AzureAPIKey"] ?? "" }
    var azureEndpoint: String { secrets["AzureEndpoint"] ?? "" }
    var azureSpeechKey: String { secrets["AzureSpeechKey"] ?? "" }
    var azureSpeechRegion: String { secrets["AzureSpeechRegion"] ?? "eastus2" }
    var vertexAPIKey: String { secrets["VertexAPIKey"] ?? "" }
    var vertexEndpoint: String { secrets["VertexEndpoint"] ?? "" }
}
