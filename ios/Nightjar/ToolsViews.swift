import GameController
import SwiftUI

/// Live physical controller tester and stick deadzone configurator (`ControllerTestActivity` parity).
struct ControllerStudioView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var controllerName: String?
    @State private var leftStick: CGPoint = .zero
    @State private var rightStick: CGPoint = .zero
    @State private var leftTrigger: Float = 0
    @State private var rightTrigger: Float = 0
    @State private var pressedLabels: [String] = []
    @State private var pollTimer: Timer?

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        statusCard
                        sticksAndTriggersCard
                        deadzoneCard
                        NavigationLink { ControllerMappingView() } label: {
                            Label("Button mapping", systemImage: "arrow.triangle.swap").frame(maxWidth: .infinity)
                        }.buttonStyle(GlassControlButtonStyle())
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Controller Studio")
            .navigationBarTitleDisplayMode(.inline)

            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
            .onAppear { startPolling() }
            .onDisappear { stopPolling() }
        }

    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "gamecontroller.fill")
                    .font(.title2)
                    .foregroundStyle(controllerName != nil ? NightjarTheme.ok : NightjarTheme.labelSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(controllerName ?? String(localized: "No physical controller detected"))
                        .font(.headline)
                        .foregroundStyle(NightjarTheme.label)
                    Text(controllerName != nil
                         ? LocalizedStringKey("Press buttons or move sticks to test input")
                         : LocalizedStringKey("Connect a Bluetooth, USB-C, or Backbone controller"))
                        .font(.caption)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }

            if !pressedLabels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pressedLabels, id: \.self) { lbl in
                            Text(lbl)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(NightjarTheme.moon))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
        .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }

    private var sticksAndTriggersCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                stickDial(title: "Left Stick", point: leftStick)
                stickDial(title: "Right Stick", point: rightStick)
            }
            .frame(maxWidth: .infinity)

            Divider().overlay(NightjarTheme.hairline)

            HStack(spacing: 14) {
                triggerMeter(title: "LT", value: leftTrigger)
                triggerMeter(title: "RT", value: rightTrigger)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
        .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }

    private var deadzoneCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Stick dead zone")
                    .font(.body.weight(.medium))
                    .foregroundStyle(NightjarTheme.label)
                Spacer()
                Text("\(Int(settings.stickDeadzonePercent.rounded()))%")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.moonInk)
            }
            Slider(value: $settings.stickDeadzonePercent, in: SettingsCatalogGen.stickDeadzonePercent.range, step: SettingsCatalogGen.stickDeadzonePercent.step)
                .tint(NightjarTheme.moon)
            Text("Ignore small stick drift near center; the inner ring above shows the active dead zone.")
                .font(.caption)
                .foregroundStyle(NightjarTheme.labelSecondary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
        .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }

    private func stickDial(title: LocalizedStringKey, point: CGPoint) -> some View {
        let size: CGFloat = 106
        let dz = CGFloat(settings.stickDeadzonePercent / 100.0)
        return VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(NightjarTheme.surfaceLow)
                    .overlay(Circle().strokeBorder(NightjarTheme.hairline, lineWidth: 1))
                Circle()
                    .strokeBorder(NightjarTheme.rubyHairline, lineWidth: 1)
                    .frame(width: size * dz, height: size * dz)
                Circle()
                    .fill(NightjarTheme.moonInk)
                    .frame(width: 14, height: 14)
                    .offset(
                        x: point.x * (size * 0.42),
                        y: -point.y * (size * 0.42)
                    )
            }
            .frame(width: size, height: size)

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(NightjarTheme.labelSecondary)
        }
    }

    private func triggerMeter(title: String, value: Float) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(NightjarTheme.label)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
            ProgressView(value: Double(value))
                .tint(NightjarTheme.moon)
        }
    }

    private func startPolling() {
        GCController.startWirelessControllerDiscovery {}
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { _ in
            Task { @MainActor in sampleController() }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        GCController.stopWirelessControllerDiscovery()
    }

    private func sampleController() {
        guard let pad = GCController.controllers().first else {
            controllerName = nil
            leftStick = .zero
            rightStick = .zero
            leftTrigger = 0
            rightTrigger = 0
            pressedLabels = []
            return
        }
        controllerName = pad.vendorName ?? String(localized: "External controller")
        guard let gp = pad.extendedGamepad else { return }
        leftStick = CGPoint(x: CGFloat(gp.leftThumbstick.xAxis.value), y: CGFloat(gp.leftThumbstick.yAxis.value))
        rightStick = CGPoint(x: CGFloat(gp.rightThumbstick.xAxis.value), y: CGFloat(gp.rightThumbstick.yAxis.value))
        leftTrigger = gp.leftTrigger.value
        rightTrigger = gp.rightTrigger.value

        var active: [String] = []
        if gp.buttonA.isPressed { active.append("A") }
        if gp.buttonB.isPressed { active.append("B") }
        if gp.buttonX.isPressed { active.append("X") }
        if gp.buttonY.isPressed { active.append("Y") }
        if gp.leftShoulder.isPressed { active.append("LB") }
        if gp.rightShoulder.isPressed { active.append("RB") }
        if gp.leftTrigger.isPressed { active.append("LT") }
        if gp.rightTrigger.isPressed { active.append("RT") }
        if gp.dpad.up.isPressed { active.append("Up") }
        if gp.dpad.down.isPressed { active.append("Down") }
        if gp.dpad.left.isPressed { active.append("Left") }
        if gp.dpad.right.isPressed { active.append("Right") }
        if gp.leftThumbstickButton?.isPressed == true { active.append("L3") }
        if gp.rightThumbstickButton?.isPressed == true { active.append("R3") }
        if gp.buttonMenu.isPressed { active.append("Menu") }
        if gp.buttonOptions?.isPressed == true { active.append("Options") }
        pressedLabels = active
    }
}

/// Obsidian Ruby Help & FAQ sheet (`HelpTopicsActivity` parity).
struct HelpTopicsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        topicCard(
                            icon: "wifi",
                            title: "Pairing & Local Network",
                            detail: "Nightjar discovers Sunshine and Rubylight hosts via mDNS on your local Wi-Fi. If your PC does not appear, enable Local Network access in iOS Settings or add it manually by IP or QR code."
                        )
                        topicCard(
                            icon: "gauge.with.dots.needle.67percent",
                            title: "Video, Bitrate & HDR",
                            detail: "1080p 60 FPS at 20 Mbps is a solid baseline over 5 GHz Wi-Fi. Enable HEVC or Automatic codec for 10-bit HDR and lower bandwidth usage."
                        )
                        topicCard(
                            icon: "gamecontroller.fill",
                            title: "In-Stream Controls",
                            detail: "Tap with 3 fingers anywhere or swipe inward from the left or right screen edge to open the 4-tab Control Center, switch touch modes, or edit the virtual controller layout."
                        )
                        topicCard(
                            icon: "hand.tap.fill",
                            title: "Touch Modes",
                            detail: "Trackpad moves the cursor relatively with two-finger scroll and right-click; Direct mouse maps taps directly onto the video frame; Multi-touch forwards native Windows touch."
                        )
                        topicCard(icon: "square.stack", title: "Profiles & Overrides", detail: "Save named profiles for different screens or connections. Values apply from global settings through the active profile, PC and game; Inherit keeps the previous layer.")
                        topicCard(icon: "wrench.and.screwdriver", title: "PC Tools & Remote Access", detail: "Open PC tools from a paired computer’s menu for link tests and remote-access checks. Host tools appear only when that PC offers the feature and your device has permission.")
                        topicCard(icon: "folder", title: "Shared Folders & Clips", detail: "Shared folders list only the folders granted to this device; writable folders also accept uploads. Replay clips and recordings are saved on the PC, not on this device.")
                        topicCard(icon: "stethoscope", title: "Troubleshooting", detail: "Open Stream Doctor from the Control Center to compare available client and PC measurements. Use Debug in Settings to export a redacted problem report when asking for help.")

                    }
                    .padding(16)
                }
            }
            .navigationTitle("Help & FAQ")
            .navigationBarTitleDisplayMode(.inline)

            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }

    }

    private func topicCard(icon: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(NightjarTheme.moonInk)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.label)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(NightjarTheme.labelSecondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).fill(NightjarTheme.surfaceHigh))
        .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline, lineWidth: 1))
    }
}
