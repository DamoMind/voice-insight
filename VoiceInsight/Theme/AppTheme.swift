import SwiftUI

enum AppTheme {
    // Background layers
    static let bgL0 = Color(hex: "0D0D0F")
    static let bgL1 = Color(hex: "1A1A1E")
    static let bgL2 = Color(hex: "252529")

    // Text
    static let textPrimary = Color(hex: "F5F5F7")
    static let textSecondary = Color(hex: "8E8E93")
    static let textPlaceholder = Color(hex: "48484A")

    // Functional
    static let recordingRed = Color(hex: "FF3B30")
    static let successGreen = Color(hex: "30D158")
    static let warningYellow = Color(hex: "FFD60A")
    static let accentBlue = Color(hex: "0A84FF")
    static let aiBackground = Color(hex: "1C1C2E")

    // Dimensions
    static let cardCornerRadius: CGFloat = 12
    static let cardSpacing: CGFloat = 12
    static let contentPadding: CGFloat = 16
    static let recordButtonSize: CGFloat = 56
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
