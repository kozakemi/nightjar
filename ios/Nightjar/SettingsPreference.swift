import Foundation

/// Storage adapters for the preferences declared in settings.toml.
struct SettingsPreference<Value: Sendable>: Sendable {
    let key: String
    let defaultValue: Value
    var help = ""
}

extension SettingsPreference where Value == Bool {
    func read(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? defaultValue
    }
}

extension SettingsPreference where Value: RawRepresentable, Value.RawValue == String {
    func read(from defaults: UserDefaults) -> Value {
        guard let raw = defaults.string(forKey: key), let value = Value(rawValue: raw) else {
            return defaultValue
        }
        return value
    }
}

extension SettingsPreference where Value: RawRepresentable, Value.RawValue: FixedWidthInteger {
    func read(from defaults: UserDefaults) -> Value {
        guard let stored = defaults.object(forKey: key) as? Int,
              let raw = Value.RawValue(exactly: stored), let value = Value(rawValue: raw) else {
            return defaultValue
        }
        return value
    }
}

struct SettingsNumberPreference: Sendable {
    let key: String
    let defaultValue: Double
    let range: ClosedRange<Double>
    let step: Double
    var help = ""

    func read(from defaults: UserDefaults) -> Double {
        guard let value = defaults.object(forKey: key) as? Double, value.isFinite else {
            return defaultValue
        }
        return validated(value)
    }

    func validated(_ value: Double) -> Double {
        guard value.isFinite else { return defaultValue }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
