import Foundation

/// Saved choice, separate from the concrete palette resolved for the current system appearance.
enum AppThemeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case dark = "dark"
    case light = "light"
    case oled = "oled"
    case highContrast = "high_contrast"

    var id: String { rawValue }

    func resolved(systemIsDark: Bool) -> ResolvedAppTheme {
        switch self {
        case .system: return systemIsDark ? .dark : .light
        case .dark: return .dark
        case .light: return .light
        case .oled: return .oled
        case .highContrast: return .highContrast
        }
    }
}

enum ResolvedAppTheme: Equatable, Sendable {
    case dark, light, oled, highContrast
}
