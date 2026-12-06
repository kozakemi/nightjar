import CryptoKit
import LocalAuthentication
import SwiftUI

/// Persistent PIN lock & biometric unlock state (`PinStore` / `PinLockActivity` parity).
@MainActor
final class PinLockStore: ObservableObject {
    private enum Keys {
        static let pinHash = "nightjar.pin.sha256"
        static let biometric = "nightjar.pin.biometric"
    }

    @Published private(set) var isPinEnabled: Bool
    @Published var biometricEnabled: Bool {
        didSet { UserDefaults.standard.set(biometricEnabled, forKey: Keys.biometric) }
    }
    @Published var isLocked: Bool

    init() {
        let hash = UserDefaults.standard.string(forKey: Keys.pinHash)
        let enabled = hash != nil && !(hash?.isEmpty ?? true)
        self.isPinEnabled = enabled
        self.biometricEnabled = UserDefaults.standard.object(forKey: Keys.biometric) as? Bool ?? true
        self.isLocked = enabled
    }

    func setPin(_ pin: String) {
        let hash = Self.hashPin(pin)
        UserDefaults.standard.set(hash, forKey: Keys.pinHash)
        isPinEnabled = true
        isLocked = false
    }

    func clearPin() {
        UserDefaults.standard.removeObject(forKey: Keys.pinHash)
        isPinEnabled = false
        isLocked = false
    }

    func verify(_ pin: String) -> Bool {
        guard let stored = UserDefaults.standard.string(forKey: Keys.pinHash) else { return true }
        let ok = Self.hashPin(pin) == stored
        if ok { isLocked = false }
        return ok
    }

    func lockIfEnabled() {
        if isPinEnabled {
            isLocked = true
        }
    }

    func authenticateWithBiometrics() async -> Bool {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        return await withCheckedContinuation { cont in
            ctx.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: String(localized: "Unlock Nightjar")
            ) { success, _ in
                Task { @MainActor in
                    if success { self.isLocked = false }
                    cont.resume(returning: success)
                }
            }
        }
    }

    private static func hashPin(_ pin: String) -> String {
        let digest = SHA256.hash(data: Data(("nightjar.pin:" + pin).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Full-screen Obsidian Ruby PIN lock overlay (`activity_pin_lock.xml` + `view_pin_pad.xml`).
struct PinLockGateView: View {
    @ObservedObject var pinStore: PinLockStore
    @State private var entered = ""
    @State private var wrongAttempt = false

    var body: some View {
        ZStack {
            NightjarStageBackdrop()

            VStack(spacing: 26) {
                Spacer()

                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(NightjarTheme.moonInk)

                VStack(spacing: 6) {
                    Text("Nightjar is locked")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(NightjarTheme.label)
                    Text(wrongAttempt ? LocalizedStringKey("Incorrect PIN, try again") : LocalizedStringKey("Enter your 4-digit PIN"))
                        .font(.subheadline)
                        .foregroundStyle(wrongAttempt ? NightjarTheme.dangerText : NightjarTheme.labelSecondary)
                }

                // 4-slot PIN dots
                HStack(spacing: 14) {
                    ForEach(0..<4, id: \.self) { idx in
                        let filled = idx < entered.count
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(filled ? NightjarTheme.rubySoft : NightjarTheme.surfaceHigh)
                            .frame(width: 52, height: 60)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        wrongAttempt ? NightjarTheme.dangerBorder : (filled ? NightjarTheme.rubyHairline : NightjarTheme.hairline),
                                        lineWidth: 1.5
                                    )
                            )
                            .overlay {
                                if filled {
                                    Circle()
                                        .fill(NightjarTheme.moonInk)
                                        .frame(width: 12, height: 12)
                                }
                            }
                    }
                }

                pinPad

                if pinStore.biometricEnabled {
                    Button {
                        Task { _ = await pinStore.authenticateWithBiometrics() }
                    } label: {
                        Label("Unlock with Face ID / Touch ID", systemImage: "faceid")
                    }
                    .buttonStyle(GlassControlButtonStyle())
                }

                Spacer()
            }
            .padding(24)
        }
        .task {
            if pinStore.biometricEnabled {
                _ = await pinStore.authenticateWithBiometrics()
            }
        }
    }

    private var pinPad: some View {
        let rows: [[String]] = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
            ["", "0", "⌫"]
        ]
        return VStack(spacing: 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 18) {
                    ForEach(row, id: \.self) { key in
                        if key.isEmpty {
                            Color.clear.frame(width: 68, height: 68)
                        } else {
                            Button {
                                handleKey(key)
                            } label: {
                                Text(key)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(NightjarTheme.label)
                                    .frame(width: 68, height: 68)
                                    .background(Circle().fill(NightjarTheme.surfaceHigh))
                                    .overlay(Circle().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func handleKey(_ key: String) {
        wrongAttempt = false
        if key == "⌫" {
            if !entered.isEmpty { entered.removeLast() }
            return
        }
        guard entered.count < 4 else { return }
        entered.append(key)
        if entered.count == 4 {
            if !pinStore.verify(entered) {
                wrongAttempt = true
                entered = ""
            }
        }
    }
}

/// Settings sheet to enable, change, or remove App PIN lock (`PinLockSettingsActivity` parity).
struct PinLockSettingsSheet: View {
    @ObservedObject var pinStore: PinLockStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(pinStore.isPinEnabled ? LocalizedStringKey("Change 4-digit PIN") : LocalizedStringKey("Set a 4-digit PIN"))
                                .font(.headline)
                                .foregroundStyle(NightjarTheme.label)

                            SecureField("New 4-digit PIN", text: $newPin)
                                .keyboardType(.numberPad)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(NightjarTheme.surfaceHighest))
                                .foregroundStyle(NightjarTheme.label)

                            SecureField("Confirm PIN", text: $confirmPin)
                                .keyboardType(.numberPad)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(NightjarTheme.surfaceHighest))
                                .foregroundStyle(NightjarTheme.label)

                            if let error {
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(NightjarTheme.dangerText)
                            }

                            Button {
                                savePin()
                            } label: {
                                Text(pinStore.isPinEnabled ? LocalizedStringKey("Update PIN") : LocalizedStringKey("Enable PIN Lock"))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(RubyPlayButtonStyle())
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
                        .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))

                        if pinStore.isPinEnabled {
                            VStack(spacing: 14) {
                                Toggle(isOn: $pinStore.biometricEnabled) {
                                    Text("Unlock with Face ID / Touch ID")
                                        .font(.body)
                                        .foregroundStyle(NightjarTheme.label)
                                }
                                .tint(NightjarTheme.moon)

                                Divider().overlay(NightjarTheme.hairline)

                                Button {
                                    pinStore.clearPin()
                                    dismiss()
                                } label: {
                                    Text("Disable PIN Lock")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(NightjarTheme.dangerText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(NightjarTheme.dangerSoftFill))
                                        .overlay(Capsule().strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
                            .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("App PIN Lock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(settings.themeMode.colorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
    }

    private func savePin() {
        let digits = newPin.filter(\.isNumber)
        guard digits.count == 4 else {
            error = String(localized: "PIN must be exactly 4 digits.")
            return
        }
        guard digits == confirmPin.filter(\.isNumber) else {
            error = String(localized: "PINs do not match.")
            return
        }
        pinStore.setPin(digits)
        dismiss()
    }
}
