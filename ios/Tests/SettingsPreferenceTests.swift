// Host-runnable storage tests; no simulator, UIKit or streaming engine required.
// swiftc -swift-version 6 ios/Nightjar/SettingsPreference.swift ios/Tests/SettingsPreferenceTests.swift -o /tmp/nightjar-settings-tests
import Foundation

private enum Codec: Int32, Sendable { case auto = 0, hevc = 2 }
private enum Layout: String, Sendable { case fit, fill }

@main
struct SettingsPreferenceTests {
    static func main() {
        let suite = "nightjar-settings-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let enabled = SettingsPreference(key: "enabled", defaultValue: true)
        precondition(enabled.read(from: defaults))
        defaults.set(false, forKey: enabled.key)
        precondition(!enabled.read(from: defaults), "An explicitly saved Off must override an On default")

        let codec = SettingsPreference(key: "codec", defaultValue: Codec.auto)
        defaults.set(Codec.hevc.rawValue, forKey: codec.key)
        precondition(codec.read(from: defaults) == .hevc)
        for invalid in [99, Int.max, Int.min] {
            defaults.set(invalid, forKey: codec.key)
            precondition(codec.read(from: defaults) == .auto, "Unknown or overflowing enum values must safely fall back")
        }

        let layout = SettingsPreference(key: "layout", defaultValue: Layout.fit)
        defaults.set("fill", forKey: layout.key)
        precondition(layout.read(from: defaults) == .fill)
        defaults.set("future-layout", forKey: layout.key)
        precondition(layout.read(from: defaults) == .fit)

        let gain = SettingsNumberPreference(key: "gain", defaultValue: 100, range: 25...400, step: 5)
        precondition(gain.read(from: defaults) == 100)
        for (stored, expected) in [(1.0, 25.0), (900.0, 400.0), (112.5, 112.5)] {
            defaults.set(stored, forKey: gain.key)
            precondition(gain.read(from: defaults) == expected, "Clamp out-of-range values without rounding valid saved values")
        }
        for invalid in [Double.nan, .infinity, -.infinity] {
            defaults.set(invalid, forKey: gain.key)
            precondition(gain.read(from: defaults) == 100, "Non-finite values must not reach a Slider or stream")
        }
        defaults.set("invalid", forKey: gain.key)
        precondition(gain.read(from: defaults) == 100)
        defaults.removeObject(forKey: gain.key)
        precondition(gain.read(from: defaults) == 100)
        print("Settings preference storage checks passed.")
    }
}
