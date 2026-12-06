import SwiftUI
import UIKit
import NightjarCore

/// Nightjar 7.0 Obsidian Ruby settings view: search, 4 main sections (Recommended, Controls, Audio, App), and foldable More settings.
struct SettingsView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var pinStore: PinLockStore
    private let engineVersion = String(cString: nightjar_ios_version())

    @State private var searchQuery = ""
    @State private var showingPinSettings = false
    @State private var showingControllerStudio = false
    @State private var showingHelp = false

    private struct StreamPreset: Identifiable {
        let id: String
        let title: String
        let resolution: StreamResolution
        let fps: StreamFrameRate
        let bitrate: Double
    }

    private let presets: [StreamPreset] = [
        StreamPreset(id: "720p60", title: "720p 60", resolution: .hd720, fps: .fps60, bitrate: 10),
        StreamPreset(id: "1080p60", title: "1080p 60", resolution: .fhd1080, fps: .fps60, bitrate: 20),
        StreamPreset(id: "1080p120", title: "1080p 120", resolution: .fhd1080, fps: .fps120, bitrate: 35),
        StreamPreset(id: "1440p120", title: "1440p 120", resolution: .qhd1440, fps: .fps120, bitrate: 55),
        StreamPreset(id: "4k60", title: "4K 60", resolution: .uhd4k, fps: .fps60, bitrate: 80)
    ]

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func matches(_ keywords: String...) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return keywords.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                searchBar

                if matches("Recommended", "Preset", "Resolution", "Frame Rate", "Bitrate", "HDR", "Quality", "Smoothness") {
                    recommendedSection
                }

                if matches("Controls", "Touch", "Haptics", "Rumble", "Trackpad", "Sensitivity", "Scroll", "Controller", "Opacity", "Deadzone", "Studio", "Shortcut", "Exit", "Quit", "Vibrate", "Auto-hide") {
                    controlsSection
                }

                if matches("Audio", "Channels", "Stereo", "Surround", "Mute", "PC speakers") {
                    audioSection
                }

                if matches("App", "Theme", "Dark", "Light", "OLED", "Contrast", "Start screen", "PIN", "Lock", "Help", "FAQ", "Local Network", "Language", "About", "Version", "Report", "Reset") {
                    appSection
                }

                if !isSearching {
                    moreSettingsToggle
                }

                if settings.settingsMoreExpanded || isSearching {
                    if matches("Video", "Codec", "H.264", "HEVC", "AV1", "YUV", "4:4:4") {
                        videoAdvancedSection
                    }

                    if matches("Display", "Image", "Scaling", "Fit", "Fill", "Stretch", "Sharpening", "External display", "Orientation", "Landscape", "Portrait", "Rotate") {
                        displaySection
                    }

                    if matches("Streaming", "Performance", "Overlay", "Recover", "Reconnect", "Control Center", "Size") {
                        streamingSection
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 108)
        }
        .sheet(isPresented: $showingPinSettings) {
            PinLockSettingsSheet(pinStore: pinStore)
        }
        .sheet(isPresented: $showingControllerStudio) {
            ControllerStudioView()
        }
        .sheet(isPresented: $showingHelp) {
            HelpTopicsView()
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(NightjarTheme.labelSecondary)
            TextField("Search settings…", text: $searchQuery)
                .foregroundStyle(NightjarTheme.label)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .glassSurface(cornerRadius: 22)
    }

    // MARK: - 1. Recommended

    private var recommendedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Recommended")
            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    // Preset Chips (`PresetChips`)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Presets")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NightjarTheme.labelSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(presets) { preset in
                                    let active = settings.resolution == preset.resolution
                                        && settings.frameRate == preset.fps
                                        && Int(settings.bitrateMbps.rounded()) == Int(preset.bitrate)
                                    Button {
                                        settings.resolution = preset.resolution
                                        settings.frameRate = preset.fps
                                        settings.bitrateMbps = preset.bitrate
                                    } label: {
                                        Text(preset.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(active ? NightjarTheme.moonInk : NightjarTheme.label)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(active ? NightjarTheme.rubySoft : NightjarTheme.surfaceHighest))
                                            .overlay(Capsule().strokeBorder(active ? NightjarTheme.rubyHairline : NightjarTheme.hairline, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Visual Preview Cards (`SettingsPreviewCard`)
                    HStack(spacing: 10) {
                        previewCard(
                            title: "Video fit",
                            value: settings.scaleMode.label,
                            icon: settings.scaleMode == .fit ? "rectangle.arrowtriangle.2.inward" : (settings.scaleMode == .fill ? "rectangle.arrowtriangle.2.outward" : "arrow.left.and.right.square")
                        ) {
                            let all = StreamScaleMode.allCases
                            if let idx = all.firstIndex(of: settings.scaleMode) {
                                settings.scaleMode = all[(idx + 1) % all.count]
                            }
                        }

                        previewCard(
                            title: "Tone",
                            value: settings.hdrEnabled && settings.codec != .h264 ? LocalizedStringKey("10-bit HDR") : LocalizedStringKey("Standard SDR"),
                            icon: settings.hdrEnabled && settings.codec != .h264 ? "sun.max.fill" : "circle.lefthalf.filled"
                        ) {
                            if settings.codec != .h264 {
                                settings.hdrEnabled.toggle()
                            }
                        }
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Resolution") {
                        Picker("Resolution", selection: $settings.resolution) {
                            ForEach(StreamResolution.allCases) { res in
                                Text(res.label).tag(res)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Frame Rate") {
                        Picker("Frame Rate", selection: $settings.frameRate) {
                            ForEach(StreamFrameRate.allCases) { fps in
                                Text(fps.title).tag(fps)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Bitrate")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.bitrateMbps.rounded())) Mbps")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.bitrateMbps, in: 5...150, step: 5)
                            .tint(NightjarTheme.moon)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.hdrEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("HDR")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text(settings.codec == .h264
                                 ? LocalizedStringKey("Requires Automatic or HEVC codec.")
                                 : LocalizedStringKey("Stream 10-bit HDR when supported by the game and display."))
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)
                    .disabled(settings.codec == .h264)
                }
            }
        }
    }

    private func previewCard(
        title: LocalizedStringKey,
        value: LocalizedStringKey,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(NightjarTheme.moonInk)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NightjarTheme.rubySoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption2)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                    Text(value)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NightjarTheme.label)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .fill(NightjarTheme.surfaceHighest.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusControl, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. Controls

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Controls")
            SettingsCard {
                VStack(spacing: 14) {
                    pickerRow("Touch mode") {
                        Picker("Touch mode", selection: $settings.touchMode) {
                            ForEach(TouchMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.enableHaptics) {
                        Text("Controller rumble haptics")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Trackpad sensitivity")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text(String(format: "%.1fx", settings.trackpadSensitivity))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.trackpadSensitivity, in: 0.5...3.0, step: 0.1)
                            .tint(NightjarTheme.moon)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.invertScroll) {
                        Text("Invert scroll direction")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.onScreenController) {
                        Text("On-screen controller by default")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    if settings.onScreenController {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Controller opacity")
                                    .font(.body)
                                    .foregroundStyle(NightjarTheme.label)
                                Spacer()
                                Text("\(Int((settings.onScreenControllerOpacity * 100).rounded()))%")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(NightjarTheme.moonInk)
                            }
                            Slider(value: $settings.onScreenControllerOpacity, in: 0.25...1.0, step: 0.05)
                                .tint(NightjarTheme.moon)
                        }
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.vibrateOnScreenControls) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vibrate on press")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Vibrate on touch button presses when using the on-screen controller.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.autoHideOnScreenControls) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Auto-hide on-screen controls")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Automatically hide touch controls while a physical controller is connected and show them again when disconnected.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("PC keyboard size")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.pcKeyboardSizePercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.pcKeyboardSizePercent, in: 30...70, step: 5)
                            .tint(NightjarTheme.moon)
                        Text("Sets how tall the on-screen PC keyboard keys are. Smaller shows more of the stream; larger is easier to hit.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("PC keyboard opacity")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.pcKeyboardOpacityPercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.pcKeyboardOpacityPercent, in: 30...100, step: 5)
                            .tint(NightjarTheme.moon)
                        Text("Makes the on-screen PC keyboard see-through. Lower it to watch the game behind the keys.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Mouse speed")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.mouseSpeedPercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.mouseSpeedPercent, in: 25...400, step: 5)
                            .tint(NightjarTheme.moon)
                        Text("Scales a connected mouse's pointer movement. Lower it for precise aiming, raise it on a high-DPI display.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Trigger dead zone")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.triggerDeadzonePercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.triggerDeadzonePercent, in: 0...30, step: 1)
                            .tint(NightjarTheme.moon)
                        Text("Ignores light trigger drift. Raise it if a worn trigger presses by itself.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.flipFaceButtons) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Flip face buttons")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Swaps A/B and X/Y to match a Nintendo-style layout. Turn it on if your pad's labels differ from the PC's.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 4) {
                        pickerRow("Stream exit shortcut") {
                            Picker("Stream exit shortcut", selection: $settings.gamepadQuitCombo) {
                                ForEach(GamepadQuitCombo.allCases) { combo in
                                    Text(combo.label).tag(combo)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(NightjarTheme.moonInk)
                        }
                        Text("Hold this button combo to exit the stream without opening the Control Center. Pick a combo your games do not use.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Button {
                        showingControllerStudio = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Controller Studio")
                                    .font(.body)
                                    .foregroundStyle(NightjarTheme.label)
                                Text("Test buttons & adjust \(Int(settings.stickDeadzonePercent.rounded()))% stick dead zone")
                                    .font(.caption)
                                    .foregroundStyle(NightjarTheme.labelSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 3. Audio

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Audio")
            SettingsCard {
                VStack(spacing: 14) {
                    pickerRow("Audio channels") {
                        Picker("Audio channels", selection: $settings.audioLayout) {
                            ForEach(AudioLayout.allCases) { layout in
                                Text(layout.label).tag(layout)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.muteAudioByDefault) {
                        Text("Mute audio by default")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Microphone gain")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.micGainPercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.micGainPercent, in: 25...400, step: 5)
                            .tint(NightjarTheme.moon)
                        Text("Scales your voice before it is sent to the PC. Raise it if you sound quiet; very high values can clip.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.micVoiceProcessing) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Echo cancellation and noise suppression")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Cleans up the microphone for voice chat. Turn it off for music or if your voice sounds processed.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.playAudioOnPC) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Play audio on PC too")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Keep sound playing on the host PC speakers during streaming.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)
                }
            }
        }
    }

    // MARK: - 4. App & Appearance

    private var appSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("App & Appearance")
            SettingsCard {
                VStack(spacing: 14) {
                    pickerRow("Theme") {
                        Picker("Theme", selection: $settings.themeMode) {
                            ForEach(AppThemeMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Start screen") {
                        Picker("Start screen", selection: $settings.startScreen) {
                            ForEach(StartScreenMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Local Network")
                                .font(.body.weight(.medium))
                                .foregroundStyle(NightjarTheme.label)
                            Text(store.localNetworkDenied ? LocalizedStringKey("Denied — required to reach your PC") : LocalizedStringKey("Allowed or pending prompt"))
                                .font(.caption)
                                .foregroundStyle(store.localNetworkDenied ? NightjarTheme.dangerText : NightjarTheme.labelSecondary)
                        }
                        Spacer()
                        Button("Settings") {
                            openAppSettings()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Language")
                                .font(.body.weight(.medium))
                                .foregroundStyle(NightjarTheme.label)
                            Text("Managed in iOS System Settings.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                        Spacer()
                        Button("Settings") {
                            openAppSettings()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    infoRow("Client", value: LocalizedStringKey("iOS / iPadOS (Native SwiftUI)"))
                    Divider().overlay(NightjarTheme.hairline)
                    infoRow("Engine", verbatimValue: "NightjarCore \(engineVersion)")
                    Divider().overlay(NightjarTheme.hairline)

                    Button {
                        showingPinSettings = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("App PIN Lock")
                                    .font(.body)
                                    .foregroundStyle(NightjarTheme.label)
                                Text(pinStore.isPinEnabled ? LocalizedStringKey("Enabled") : LocalizedStringKey("Off"))
                                    .font(.caption)
                                    .foregroundStyle(pinStore.isPinEnabled ? NightjarTheme.ok : NightjarTheme.labelSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .buttonStyle(.plain)

                    Divider().overlay(NightjarTheme.hairline)

                    Button {
                        showingHelp = true
                    } label: {
                        HStack {
                            Text("Help & FAQ")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .buttonStyle(.plain)

                    Divider().overlay(NightjarTheme.hairline)

                    ShareLink(item: diagnosticReport()) {
                        Label("Export problem report", systemImage: "square.and.arrow.up")
                            .font(.body.weight(.medium))
                            .foregroundStyle(NightjarTheme.moonInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Button {
                        settings.resetDefaults()
                    } label: {
                        Text("Reset to defaults")
                            .font(.body.weight(.medium))
                            .foregroundStyle(NightjarTheme.dangerText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    // MARK: - More Settings Fold (`FoldPreference`)

    private var moreSettingsToggle: some View {
        Button {
            settings.settingsMoreExpanded.toggle()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("More settings")
                        .font(.headline)
                        .foregroundStyle(NightjarTheme.label)
                    Text("Video codec, Display & image, Streaming")
                        .font(.caption)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
                Spacer()
                Image(systemName: settings.settingsMoreExpanded ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NightjarTheme.moonInk)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                    .fill(NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var videoAdvancedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Video")
            SettingsCard {
                VStack(spacing: 14) {
                    pickerRow("Video Codec") {
                        Picker("Video Codec", selection: $settings.codec) {
                            ForEach(StreamCodec.availableCases) { codec in
                                Text(codec.label).tag(codec)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.yuv444) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("YUV 4:4:4")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Full-chroma color for sharper text when supported by the host.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)
                }
            }
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Display & image")
            SettingsCard {
                VStack(spacing: 14) {
                    pickerRow("Scaling mode") {
                        Picker("Scaling mode", selection: $settings.scaleMode) {
                            ForEach(StreamScaleMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Image sharpening") {
                        Picker("Image sharpening", selection: $settings.sharpness) {
                            ForEach(StreamSharpness.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.useExternalDisplay) {
                        Text("External display")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Stream orientation") {
                        Picker("Stream orientation", selection: $settings.streamOrientation) {
                            ForEach(StreamOrientationMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }
                }
            }
        }
    }

    private var streamingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Streaming")
            SettingsCard {
                VStack(spacing: 14) {
                    Toggle(isOn: $settings.showPerformanceOverlay) {
                        Text("Performance overlay")
                            .font(.body)
                            .foregroundStyle(NightjarTheme.label)
                    }
                    .tint(NightjarTheme.moon)

                    Divider().overlay(NightjarTheme.hairline)

                    pickerRow("Overlay position") {
                        Picker("Overlay position", selection: $settings.overlayPosition) {
                            ForEach(OverlayPosition.allCases) { position in
                                Text(position.label).tag(position)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(NightjarTheme.moonInk)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    VStack(alignment: .leading, spacing: 4) {
                        pickerRow("Control Center size") {
                            Picker("Control Center size", selection: $settings.controlCenterScale) {
                                ForEach(ControlCenterScale.allCases) { scale in
                                    Text(scale.label).tag(scale)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(NightjarTheme.moonInk)
                        }
                        Text("Adjusts the size of the in-stream Control Center without scaling the game video. Automatic uses the default size.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    Toggle(isOn: $settings.autoRecoverStream) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recover interrupted streams")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Text("Automatically reconnect when the connection drops unexpectedly.")
                                .font(.caption)
                                .foregroundStyle(NightjarTheme.labelSecondary)
                        }
                    }
                    .tint(NightjarTheme.moon)
                }
            }
        }
    }

    // MARK: - Helpers

    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func diagnosticReport() -> String {
        let dev = UIDevice.current
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let hostLines = store.hosts.map { h in
            "  - \(h.entry.name): state=\(h.state), paired=\(h.paired)"
        }.joined(separator: "\n")
        return """
        Nightjar Diagnostic Report (Redacted)
        ======================================
        App: Nightjar iOS \(appVersion)
        Engine: NightjarCore \(engineVersion)
        Device: \(dev.model) (\(dev.systemName) \(dev.systemVersion))
        AV1 Hardware Decode: \(StreamCodec.isAv1HardwareSupported)
        Local Network Denied: \(store.localNetworkDenied)

        Stream Settings:
          Resolution: \(settings.resolution.rawValue)
          FPS: \(settings.frameRate.rawValue)
          Bitrate: \(Int(settings.bitrateMbps.rounded())) Mbps
          Codec: \(settings.codec.rawValue) (HDR=\(settings.hdrEnabled), YUV444=\(settings.yuv444))
          Scale: \(settings.scaleMode.rawValue), Sharpening: \(settings.sharpness.rawValue)
          Audio Channels: \(settings.audioLayout.rawValue), PlayOnPC=\(settings.playAudioOnPC)
          TouchMode: \(settings.touchMode.rawValue), Haptics=\(settings.enableHaptics)
          AutoRecover: \(settings.autoRecoverStream)
          Overrides: hosts=\(settings.hostOverrides.count), games=\(settings.gameOverrides.count)

        Known Hosts (\(store.hosts.count)):
        \(hostLines.isEmpty ? "  (none)" : hostLines)
        """
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NightjarTheme.labelSecondary)
            .padding(.horizontal, 4)
    }

    private func pickerRow<Content: View>(_ label: LocalizedStringKey, @ViewBuilder picker: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(NightjarTheme.label)
            Spacer()
            picker()
        }
    }

    private func infoRow(_ label: LocalizedStringKey, value: LocalizedStringKey) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(NightjarTheme.label)
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(NightjarTheme.labelSecondary)
        }
    }

    private func infoRow(_ label: LocalizedStringKey, verbatimValue: String) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(NightjarTheme.label)
            Spacer()
            Text(verbatimValue)
                .font(.subheadline)
                .foregroundStyle(NightjarTheme.labelSecondary)
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                    .fill(NightjarTheme.surfaceHigh)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup, style: .continuous)
                    .strokeBorder(NightjarTheme.hairline, lineWidth: 1)
            )
    }
}

enum OverrideScope: Identifiable {
    case host(uuid: String, name: String)
    case game(hostUuid: String, appId: Int32, name: String)

    var id: String {
        switch self {
        case .host(let u, _): return "h:\(u)"
        case .game(let u, let id, _): return "g:\(u)/\(id)"
        }
    }

    var title: String {
        switch self {
        case .host(_, let name), .game(_, _, let name): return name
        }
    }
}

/// Per-PC or Per-game override editor styled in Obsidian Ruby cards (`SettingsCard`).
struct StreamOverrideSheet: View {
    let scope: OverrideScope
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft = StreamOverride()

    var body: some View {
        NavigationStack {
            ZStack {
                NightjarStageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        overrideSectionHeader("Video")
                        SettingsCard {
                            VStack(spacing: 14) {
                                overrideRow("Resolution") {
                                    Picker("Resolution", selection: $draft.resolution) {
                                        Text("Inherit").tag(StreamResolution?.none)
                                        ForEach(StreamResolution.allCases) { res in
                                            Text(res.label).tag(StreamResolution?.some(res))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Frame Rate") {
                                    Picker("Frame Rate", selection: $draft.frameRate) {
                                        Text("Inherit").tag(StreamFrameRate?.none)
                                        ForEach(StreamFrameRate.allCases) { fps in
                                            Text(fps.title).tag(StreamFrameRate?.some(fps))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Bitrate") {
                                    Picker("Bitrate", selection: $draft.bitrateMbps) {
                                        Text("Inherit").tag(Double?.none)
                                        ForEach([10.0, 20.0, 35.0, 50.0, 80.0, 120.0, 150.0], id: \.self) { mbps in
                                            Text("\(Int(mbps)) Mbps").tag(Double?.some(mbps))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Video Codec") {
                                    Picker("Video Codec", selection: $draft.codec) {
                                        Text("Inherit").tag(StreamCodec?.none)
                                        ForEach(StreamCodec.availableCases) { c in
                                            Text(c.label).tag(StreamCodec?.some(c))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("HDR") {
                                    Picker("HDR", selection: $draft.hdrEnabled) {
                                        Text("Inherit").tag(Bool?.none)
                                        Text("On").tag(Bool?.some(true))
                                        Text("Off").tag(Bool?.some(false))
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("YUV 4:4:4") {
                                    Picker("YUV 4:4:4", selection: $draft.yuv444) {
                                        Text("Inherit").tag(Bool?.none)
                                        Text("On").tag(Bool?.some(true))
                                        Text("Off").tag(Bool?.some(false))
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                            }
                        }

                        overrideSectionHeader("Display & Audio")
                        SettingsCard {
                            VStack(spacing: 14) {
                                overrideRow("Scaling mode") {
                                    Picker("Scaling mode", selection: $draft.scaleMode) {
                                        Text("Inherit").tag(StreamScaleMode?.none)
                                        ForEach(StreamScaleMode.allCases) { m in
                                            Text(m.label).tag(StreamScaleMode?.some(m))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Image sharpening") {
                                    Picker("Image sharpening", selection: $draft.sharpness) {
                                        Text("Inherit").tag(StreamSharpness?.none)
                                        ForEach(StreamSharpness.allCases) { s in
                                            Text(s.label).tag(StreamSharpness?.some(s))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Audio channels") {
                                    Picker("Audio channels", selection: $draft.audioLayout) {
                                        Text("Inherit").tag(AudioLayout?.none)
                                        ForEach(AudioLayout.allCases) { a in
                                            Text(a.label).tag(AudioLayout?.some(a))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Stream orientation") {
                                    Picker("Stream orientation", selection: $draft.orientation) {
                                        Text("Inherit").tag(StreamOrientationMode?.none)
                                        ForEach(StreamOrientationMode.allCases) { o in
                                            Text(o.label).tag(StreamOrientationMode?.some(o))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                            }
                        }

                        overrideSectionHeader("Controls & Session")
                        SettingsCard {
                            VStack(spacing: 14) {
                                overrideRow("Touch mode") {
                                    Picker("Touch mode", selection: $draft.touchMode) {
                                        Text("Inherit").tag(TouchMode?.none)
                                        ForEach(TouchMode.allCases) { m in
                                            Text(m.label).tag(TouchMode?.some(m))
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("On-screen controller") {
                                    Picker("On-screen controller", selection: $draft.onScreenController) {
                                        Text("Inherit").tag(Bool?.none)
                                        Text("On").tag(Bool?.some(true))
                                        Text("Off").tag(Bool?.some(false))
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                                Divider().overlay(NightjarTheme.hairline)
                                overrideRow("Quit game when you leave") {
                                    Picker("Quit game when you leave", selection: $draft.quitOnLeave) {
                                        Text("Inherit").tag(Bool?.none)
                                        Text("On").tag(Bool?.some(true))
                                        Text("Off").tag(Bool?.some(false))
                                    }
                                    .pickerStyle(.menu)
                                    .tint(NightjarTheme.moonInk)
                                }
                            }
                        }

                        if !draft.isEmpty {
                            Button {
                                draft = StreamOverride()
                            } label: {
                                Text("Clear overrides")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(NightjarTheme.dangerText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(NightjarTheme.dangerSoftFill))
                                    .overlay(Capsule().strokeBorder(NightjarTheme.dangerBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(scope.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                        dismiss()
                    }
                    .foregroundStyle(NightjarTheme.moonInk)
                }
            }
            .onAppear {
                switch scope {
                case .host(let uuid, _):
                    draft = settings.hostOverride(for: uuid)
                case .game(let hostUuid, let appId, _):
                    draft = settings.gameOverride(hostUuid: hostUuid, appId: appId)
                }
            }
        }
        .preferredColorScheme(settings.themeMode.colorScheme)
    }

    private func overrideSectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NightjarTheme.labelSecondary)
            .padding(.horizontal, 4)
    }

    private func overrideRow<Content: View>(_ label: LocalizedStringKey, @ViewBuilder picker: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(NightjarTheme.label)
            Spacer()
            picker()
        }
    }

    private func save() {
        switch scope {
        case .host(let uuid, _):
            settings.setHostOverride(draft, for: uuid)
        case .game(let hostUuid, let appId, _):
            settings.setGameOverride(draft, hostUuid: hostUuid, appId: appId)
        }
    }
}
