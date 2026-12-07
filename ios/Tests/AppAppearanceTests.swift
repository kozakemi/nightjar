import Foundation

@main
struct AppAppearanceTests {
    static func main() throws {
        precondition(AppThemeMode.system.resolved(systemIsDark: false) == .light)
        precondition(AppThemeMode.system.resolved(systemIsDark: true) == .dark)
        let fixed: [(AppThemeMode, ResolvedAppTheme)] = [
            (.dark, .dark), (.light, .light), (.oled, .oled), (.highContrast, .highContrast)
        ]
        let suite = "nightjar-appearance-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preference = SettingsPreference(key: "nightjar.app.theme", defaultValue: AppThemeMode.system)
        precondition(preference.read(from: defaults) == .system)
        for (choice, expected) in fixed {
            for dark in [false, true] {
                precondition(choice.resolved(systemIsDark: dark) == expected, "Manual themes must not track system changes")
            }
            defaults.set(choice.rawValue, forKey: preference.key)
            precondition(preference.read(from: defaults) == choice, "Existing saved themes must be retained")
            let data = try JSONEncoder().encode(choice)
            let decoded = try JSONDecoder().decode(AppThemeMode.self, from: data)
            precondition(decoded == choice)
        }
        defaults.set("system", forKey: preference.key)
        precondition(preference.read(from: defaults) == .system)
        defaults.set("unknown-future-theme", forKey: preference.key)
        precondition(preference.read(from: defaults) == .system)
        print("Appearance resolution and saved-choice checks passed.")
    }
}
