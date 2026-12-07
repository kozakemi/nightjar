import SwiftUI
import UIKit
import NightjarCore

/// Android-ordered settings overview with searchable sections and focused sub-pages.
struct SettingsView: View {
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedPage: Page = .recommended
    @State private var toolsHost: HostSummary?
    @State private var overrideScope: OverrideScope?
    @EnvironmentObject private var pinStore: PinLockStore
    private let engineVersion = String(cString: nightjar_ios_version())

    @Binding var searchQuery: String
    @Binding var searchRequested: Bool
    var searchRequestID: UUID
    var onDetailChange: (Bool) -> Void = { _ in }
    @State private var navigationPath: [Page] = []
    @FocusState private var searchFocused: Bool
    @State private var showingPinSettings = false
    @State private var showingControllerStudio = false
    @State private var showingHelp = false
    @State private var confirmingReset = false
    @State private var showingShortcuts = false
    @State private var appMoreExpanded = false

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

    private enum Page: String, CaseIterable, Identifiable {
        case recommended = "Recommended"
        case controller = "Controller"
        case input = "Touch & keyboard"
        case audio = "Audio"
        case app = "App"
        case presets = "Presets"
        case profiles = "Profiles"
        case video = "Video"
        case display = "Display"
        case streaming = "Streaming"
        case advanced = "Advanced"
        case debug = "Debug"

        var id: String { rawValue }
        var folded: Bool { [.presets, .profiles, .video, .display, .streaming, .advanced, .debug].contains(self) }

        var icon: String {
            switch self {
            case .recommended: return "star"
            case .controller: return "gamecontroller"
            case .input: return "keyboard"
            case .audio: return "speaker.wave.2"
            case .app: return "gearshape"
            case .presets: return "slider.horizontal.3"
            case .profiles: return "folder"
            case .video: return "film"
            case .display: return "display"
            case .streaming: return "network"
            case .advanced: return "slider.horizontal.3"
            case .debug: return "stethoscope"
            }
        }
    }

    // Search the actual localized row labels, including controls behind More settings.
    // English source labels remain searchable when a different app language is selected.
    private func matches(_ page: Page) -> Bool {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return ([page.rawValue] + searchLabels(page)).contains {
            $0.localizedCaseInsensitiveContains(query)
                || NSLocalizedString($0, comment: "").localizedCaseInsensitiveContains(query)
        }
    }

    private func searchLabels(_ page: Page) -> [String] {
        switch page {
        case .recommended:
            return ["Resolution", "Frame Rate", "Bitrate", "Automatic bitrate", "HDR", "Video fit", "Tone", "Console Home"]
        case .controller:
            return ["Controller rumble haptics", "On-screen controller by default", "Controller opacity",
                    "Vibrate on press", "Auto-hide on-screen controls", "Trigger dead zone", "Flip face buttons",
                    "Stream exit shortcut", "Controller Studio", "Stick dead zone", "Button mapping"]
        case .input:
            return ["Touch mode", "Trackpad sensitivity", "Invert scroll direction", "PC keyboard size",
                    "PC keyboard opacity", "Mouse speed", "Keyboard shortcuts"]
        case .audio:
            return ["Audio channels", "Stereo", "Surround", "Mute audio by default", "Microphone gain",
                    "Echo cancellation and noise suppression", "Play audio on PC too"]
        case .app:
            return ["Theme", "Follow system", "Dark", "Light", "OLED Black", "High Contrast", "Start screen", "Local Network",
                    "Language", "Client", "Engine", "Version", "App PIN Lock", "Help & FAQ",
                    "Export problem report", "Reset to defaults"]
        case .presets: return ["Presets", "Resolution", "Frame Rate", "Bitrate", "720p 60", "1080p 60", "1080p 120", "1440p 120", "4K 60"]
        case .profiles: return ["Profiles", "Create profile", "Rename", "Active profile"]
        case .video:
            return ["Automatic bitrate", "Full color range", "SDR 10-bit", "Resolution", "Frame Rate", "Bitrate", "HDR", "Video Codec", "Automatic", "H.264", "HEVC", "AV1", "YUV 4:4:4"]
        case .display:
            return ["Scaling mode", "Fit", "Fill", "Stretch", "Image sharpening", "External display", "Stream orientation"]
        case .advanced: return ["PC tools", "Per-PC settings", "Overrides"]
        case .debug: return ["Export problem report", "Engine", "Version", "Local Network", "AV1"]
        case .streaming:
            return ["Performance overlay", "Overlay position", "Control Center size", "Wait through network dropouts", "Recover interrupted streams", "Reconnect"]
        }
    }

    private var isWide: Bool { sizeClass == .regular }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            HStack(spacing: 0) {
                overview.frame(maxWidth: isWide ? 320 : .infinity)
                if isWide {
                    Divider().overlay(NightjarTheme.hairline)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(LocalizedStringKey(selectedPage.rawValue))
                            .font(.title2.weight(.semibold)).foregroundStyle(NightjarTheme.label).padding(20)
                        detail(selectedPage)
                    }.frame(maxWidth: .infinity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                detail(page)
                    .navigationTitle(Text(LocalizedStringKey(page.rawValue)))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
                    .toolbarBackground(NightjarTheme.surface, for: .navigationBar)
            }
        }
        .tint(NightjarTheme.moonInk)
        .onAppear { onDetailChange(!isWide && !navigationPath.isEmpty) }
        .onDisappear { onDetailChange(false) }
        .onChange(of: navigationPath) { _, path in onDetailChange(!isWide && !path.isEmpty) }
        .onChange(of: searchRequestID) { _, _ in
            navigationPath = []
            searchFocused = true
        }
        .onChange(of: searchRequested) { _, requested in
            if requested {
                navigationPath = []
                searchFocused = true
            } else {
                searchFocused = false
                searchQuery = ""
            }
        }
        .sheet(item: $toolsHost) { HostToolsView(host: $0) }
        .sheet(item: $overrideScope) { StreamOverrideSheet(scope: $0) }
        .sheet(isPresented: $showingPinSettings) {
            PinLockSettingsSheet(pinStore: pinStore)
        }
        .sheet(isPresented: $showingControllerStudio) {
            ControllerStudioView()
        }
        .sheet(isPresented: $showingShortcuts) { ShortcutsView() }
        .sheet(isPresented: $showingHelp) {
            HelpTopicsView()
        }
        .alert("Reset global settings?", isPresented: $confirmingReset) {
            Button("Reset to defaults", role: .destructive) { settings.resetDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restores streaming and app preferences to their defaults. Saved PCs, PIN lock and per-PC/game overrides are kept.")
        }
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if searchRequested || isSearching { searchBar }
                VStack(spacing: 0) {
                    ForEach(Page.allCases.filter { !$0.folded && matches($0) }) { page in
                        sectionLink(page)
                        overviewDivider
                    }
                    if !isSearching { moreSettingsToggle }
                    if settings.settingsMoreExpanded || isSearching {
                        ForEach(Page.allCases.filter { $0.folded && matches($0) }) { page in
                            overviewDivider
                            sectionLink(page)
                        }
                    }
                }
                .background(NightjarTheme.surface, in: RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup))
                .overlay(RoundedRectangle(cornerRadius: NightjarTheme.radiusGroup).strokeBorder(NightjarTheme.hairline))
                if isSearching && !Page.allCases.contains(where: matches) {
                    ContentUnavailableView.search(text: searchQuery)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 108)
        }
        .background { NightjarStageBackdrop() }
        .scrollDismissesKeyboard(.interactively)
    }

    private var overviewDivider: some View {
        Divider().overlay(NightjarTheme.hairline).padding(.leading, 50).padding(.trailing, 14)
    }

    private func detail(_ page: Page) -> some View {
        ScrollView {
            pageContent(page)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(16).padding(.bottom, 108)
        }.background { NightjarStageBackdrop() }
    }

    @ViewBuilder
    private func sectionLink(_ page: Page) -> some View {
        if isWide {
            Button { selectedPage = page } label: { sectionLinkLabel(page) }
                .buttonStyle(.plain)
                .accessibilityValue(selectedPage == page ? Text("Selected") : Text(""))
        } else {
            NavigationLink(value: page) { sectionLinkLabel(page) }.buttonStyle(.plain)
        }
    }

    private func sectionLinkLabel(_ page: Page) -> some View {
        HStack(spacing: 12) {
            Image(systemName: page.icon)
                .font(.system(size: 22))
                .foregroundStyle(NightjarTheme.label)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(page.rawValue))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NightjarTheme.label)
                sectionSummary(page)
                    .font(.system(size: 13))
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 14))
                .foregroundStyle(NightjarTheme.labelSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .background(isWide && selectedPage == page ? NightjarTheme.rubySoft : .clear)
    }

    @ViewBuilder
    private func sectionSummary(_ page: Page) -> some View {
        switch page {
        case .profiles: Text(settings.activeProfile?.name ?? String(localized: "Global settings"))
        case .recommended: Text("Quick presets for smoothness, quality, and HDR.")
        case .presets: Text("Resolution, frame rate and bitrate presets")
        case .video:
            Text("\(settings.resolution.rawValue) · \(settings.frameRate.rawValue) FPS · \(Int(settings.bitrateMbps.rounded())) Mbps")
        case .controller: Text("Controller Studio, rumble and on-screen controls")
        case .input: Text("Touch mode, mouse and PC keyboard")
        case .audio: Text(settings.audioLayout.label)
        case .app: Text("Language, help and about · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
        case .display: Text(settings.scaleMode.label)
        case .streaming: Text("Performance overlay and connection recovery")
        case .advanced: Text("PC tools and settings layers")
        case .debug: Text("Diagnostics and problem reports")
        }
    }

    @ViewBuilder
    private func pageContent(_ page: Page) -> some View {
        switch page {
        case .advanced: advancedSection
        case .debug: debugSection
        case .presets: presetsSection
        case .profiles: ProfilesView()
        case .recommended: recommendedSection
        case .controller: controllerSection
        case .input: inputSection
        case .audio: audioSection
        case .app: appSection
        case .video:
            VStack(spacing: 18) {
                videoQualitySection
                videoAdvancedSection
            }
        case .display: displaySection
        case .streaming: streamingSection
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(NightjarTheme.labelSecondary)
            TextField("Search settings…", text: $searchQuery)
                .focused($searchFocused)
                .foregroundStyle(NightjarTheme.label)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                searchQuery = ""
                searchRequested = false
                searchFocused = false
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(NightjarTheme.labelSecondary)
                    .frame(width: 32, height: 44)
            }
            .accessibilityLabel(Text("Close search"))
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .glassSurface(cornerRadius: 22)
        .onAppear { searchFocused = searchRequested }
    }

    // MARK: - 1. Recommended

    private var presetsSection: some View {
        SettingsCard {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                ForEach(presets) { preset in
                    let active = !settings.automaticBitrate && settings.resolution == preset.resolution
                        && settings.frameRate == preset.fps
                        && Int(settings.bitrateMbps.rounded()) == Int(preset.bitrate)
                    Button {
                        settings.resolution = preset.resolution
                        settings.frameRate = preset.fps
                        settings.bitrateMbps = preset.bitrate
                        settings.automaticBitrate = false
                    } label: {
                        Text(preset.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(active ? NightjarTheme.moonInk : NightjarTheme.label)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(active ? NightjarTheme.rubySoft : .clear))
                            .overlay(Capsule().strokeBorder(active ? NightjarTheme.rubyHairline : NightjarTheme.hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private var recommendedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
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

                        if settings.codec != .h264 {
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
                    }

                    Divider().overlay(NightjarTheme.hairline)

                    videoQualityRows
                    Divider().overlay(NightjarTheme.hairline)
                    Toggle("Console Home", isOn: $settings.consoleHomeEnabled)
                        .tint(NightjarTheme.moon)
                    Text(LocalizedStringKey(SettingsCatalogGen.consoleHomeEnabled.help))
                        .font(.caption)
                        .foregroundStyle(NightjarTheme.labelSecondary)
                }
            }
        }
    }

    private var videoQualitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard { videoQualityRows }
        }
    }

    private var videoQualityRows: some View {
        VStack(spacing: 14) {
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

            Toggle("Automatic bitrate", isOn: $settings.automaticBitrate).tint(NightjarTheme.moon)
            Text(LocalizedStringKey(SettingsCatalogGen.automaticBitrate.help))
                .font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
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
                Slider(value: $settings.bitrateMbps, in: SettingsCatalogGen.bitrateMbps.range, step: SettingsCatalogGen.bitrateMbps.step)
                    .disabled(settings.automaticBitrate)
                    .tint(NightjarTheme.moon)
            }

            Divider().overlay(NightjarTheme.hairline)

            if settings.codec != .h264 {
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

    private var controllerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                VStack(spacing: 14) {
                    Toggle(isOn: $settings.enableHaptics) {
                        Text("Controller rumble haptics")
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
                            Slider(value: $settings.onScreenControllerOpacity, in: SettingsCatalogGen.onScreenControllerOpacity.range, step: SettingsCatalogGen.onScreenControllerOpacity.step)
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
                            Text("Trigger dead zone")
                                .font(.body)
                                .foregroundStyle(NightjarTheme.label)
                            Spacer()
                            Text("\(Int(settings.triggerDeadzonePercent.rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NightjarTheme.moonInk)
                        }
                        Slider(value: $settings.triggerDeadzonePercent, in: SettingsCatalogGen.triggerDeadzonePercent.range, step: SettingsCatalogGen.triggerDeadzonePercent.step)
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
                                Text(verbatim: String(format: NSLocalizedString("Test buttons & adjust %@%% stick dead zone", comment: ""), String(Int(settings.stickDeadzonePercent.rounded()))))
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

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                VStack(spacing: 14) {
                    Button { showingShortcuts = true } label: {
                        Label("Keyboard shortcuts", systemImage: "command").frame(maxWidth: .infinity, alignment: .leading)
                    }.foregroundStyle(NightjarTheme.moonInk)
                    Divider().overlay(NightjarTheme.hairline)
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
                        Slider(value: $settings.trackpadSensitivity, in: SettingsCatalogGen.trackpadSensitivity.range, step: SettingsCatalogGen.trackpadSensitivity.step)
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
                        Slider(value: $settings.pcKeyboardSizePercent, in: SettingsCatalogGen.pcKeyboardSizePercent.range, step: SettingsCatalogGen.pcKeyboardSizePercent.step)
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
                        Slider(value: $settings.pcKeyboardOpacityPercent, in: SettingsCatalogGen.pcKeyboardOpacityPercent.range, step: SettingsCatalogGen.pcKeyboardOpacityPercent.step)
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
                        Slider(value: $settings.mouseSpeedPercent, in: SettingsCatalogGen.mouseSpeedPercent.range, step: SettingsCatalogGen.mouseSpeedPercent.step)
                            .tint(NightjarTheme.moon)
                        Text("Scales a connected mouse's pointer movement. Lower it for precise aiming, raise it on a high-DPI display.")
                            .font(.caption)
                            .foregroundStyle(NightjarTheme.labelSecondary)
                    }
                }
            }
        }
    }

    // MARK: - 3. Audio

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                        Slider(value: $settings.micGainPercent, in: SettingsCatalogGen.micGainPercent.range, step: SettingsCatalogGen.micGainPercent.step)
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
                        withAnimation(.easeInOut(duration: 0.18)) { appMoreExpanded.toggle() }
                    } label: {
                        HStack {
                            Text("More settings")
                            Spacer()
                            Image(systemName: appMoreExpanded ? "chevron.up" : "chevron.down")
                        }.foregroundStyle(NightjarTheme.label).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(appMoreExpanded ? Text("Expanded") : Text("Collapsed"))
                    if appMoreExpanded || isSearching {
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

                        infoRow("Client", value: LocalizedStringKey("iOS / iPadOS"))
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
                            confirmingReset = true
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
    }

    // MARK: - More Settings Fold (`FoldPreference`)

    private var moreSettingsToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { settings.settingsMoreExpanded.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: settings.settingsMoreExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 20)).frame(width: 22)
                Text("More settings").font(.system(size: 16, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(NightjarTheme.label)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(settings.settingsMoreExpanded ? Text("Expanded") : Text("Collapsed"))
    }

    private var videoAdvancedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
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

                    Toggle("SDR 10-bit", isOn: $settings.sdrTenBit).tint(NightjarTheme.moon)
                    Text(LocalizedStringKey(SettingsCatalogGen.sdrTenBit.help))
                        .font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
                    Divider().overlay(NightjarTheme.hairline)
                    Toggle("Full color range", isOn: $settings.fullColorRange).tint(NightjarTheme.moon)
                    Text(LocalizedStringKey(SettingsCatalogGen.fullColorRange.help))
                        .font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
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

                    pickerRow("Wait through network dropouts") {
                        Picker("Wait through network dropouts", selection: $settings.networkGrace) {
                            ForEach(NetworkGrace.allCases) { Text($0.label).tag($0) }
                        }.tint(NightjarTheme.moonInk)
                    }
                    Text(LocalizedStringKey(SettingsCatalogGen.networkGrace.help))
                        .font(.caption).foregroundStyle(NightjarTheme.labelSecondary)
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

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader("Per-PC settings")
            SettingsCard {
                VStack(spacing: 14) {
                    ForEach(store.hosts) { host in
                        Button {
                            overrideScope = .host(uuid: host.id, name: store.displayName(for: host))
                        } label: {
                            HStack {
                                Text(store.displayName(for: host)).foregroundStyle(NightjarTheme.label)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(NightjarTheme.labelSecondary)
                            }.frame(minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                    if store.hosts.isEmpty {
                        Text("No PCs yet").foregroundStyle(NightjarTheme.labelSecondary)
                    }
                }
            }
            sectionHeader("PC tools")
            SettingsCard {
                VStack(spacing: 14) {
                    ForEach(store.hosts.filter(\.paired)) { host in
                        Button { toolsHost = host } label: {
                            HStack {
                                Text(store.displayName(for: host)).foregroundStyle(NightjarTheme.label)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(NightjarTheme.labelSecondary)
                            }.frame(minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                    if !store.hosts.contains(where: \.paired) {
                        Text("No PCs yet").foregroundStyle(NightjarTheme.labelSecondary)
                    }
                }
            }
        }
    }

    private var debugSection: some View {
        SettingsCard {
            VStack(spacing: 14) {
                infoRow("Engine", verbatimValue: "NightjarCore \(engineVersion)")
                Divider().overlay(NightjarTheme.hairline)
                infoRow("AV1", value: StreamCodec.isAv1HardwareSupported ? "Supported" : "Not supported")
                Divider().overlay(NightjarTheme.hairline)
                infoRow("Local Network", value: store.localNetworkDenied ? "Denied — required to reach your PC" : "Allowed or pending prompt")
                Divider().overlay(NightjarTheme.hairline)
                ShareLink(item: diagnosticReport()) {
                    Label("Export problem report", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .fill(NightjarTheme.surface)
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
    case profile(id: String, name: String)

    var id: String {
        switch self {
        case .host(let u, _): return "h:\(u)"
        case .profile(let id, _): return "p:\(id)"
        case .game(let u, let id, _): return "g:\(u)/\(id)"
        }
    }

    var title: String {
        switch self {
        case .host(_, let name), .game(_, _, let name), .profile(_, let name): return name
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
                                        ForEach(Array(Set([5.0, 10.0, 20.0, 35.0, 50.0, 80.0, 120.0, 150.0] + [draft.bitrateMbps].compactMap { $0 })).sorted(), id: \.self) { mbps in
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

                        overrideSectionHeader("Audio & Input")
                        SettingsCard {
                            VStack(spacing: 14) {
                                optionalToggle("Automatic bitrate", keyPath: \.automaticBitrate)
                                optionalToggle("SDR 10-bit", keyPath: \.sdrTenBit)
                                optionalToggle("Full color range", keyPath: \.fullColorRange)
                                optionalChoice("Wait through network dropouts", keyPath: \.networkGrace, choices: NetworkGrace.allCases, label: { $0.label })
                                optionalToggle("Play audio on PC too", keyPath: \.playAudioOnPC)
                                optionalToggle("Mute audio by default", keyPath: \.muteAudioByDefault)
                                optionalNumber("Trackpad sensitivity", keyPath: \.trackpadSensitivity, choices: [0.5, 1, 1.4, 2, 3], unit: "x")
                                optionalToggle("Invert scroll direction", keyPath: \.invertScroll)
                                optionalToggle("Controller rumble haptics", keyPath: \.enableHaptics)
                                optionalNumber("Stick dead zone", keyPath: \.stickDeadzonePercent, choices: [0, 2, 5, 7, 10, 15, 30], unit: "%")
                                optionalNumber("Trigger dead zone", keyPath: \.triggerDeadzonePercent, choices: [0, 2, 5, 10, 20, 30], unit: "%")
                                optionalNumber("Mouse speed", keyPath: \.mouseSpeedPercent, choices: [25, 50, 100, 150, 200, 400], unit: "%")
                                optionalChoice("Overlay position", keyPath: \.overlayPosition, choices: OverlayPosition.allCases, label: { $0.label })
                                optionalChoice("Control Center size", keyPath: \.controlCenterScale, choices: ControlCenterScale.allCases, label: { $0.label })
                                optionalNumber("PC keyboard size", keyPath: \.pcKeyboardSizePercent, choices: [30, 40, 50, 60, 70], unit: "%")
                                optionalNumber("PC keyboard opacity", keyPath: \.pcKeyboardOpacityPercent, choices: [30, 50, 70, 90, 100], unit: "%")
                                optionalNumber("Microphone gain", keyPath: \.micGainPercent, choices: [25, 50, 100, 150, 200, 400], unit: "%")
                                optionalToggle("Echo cancellation and noise suppression", keyPath: \.micVoiceProcessing)
                                optionalToggle("Flip face buttons", keyPath: \.flipFaceButtons)
                                optionalChoice("Stream exit shortcut", keyPath: \.gamepadQuitCombo, choices: GamepadQuitCombo.allCases, label: { $0.label })
                                optionalToggle("Vibrate on press", keyPath: \.vibrateOnScreenControls)
                                optionalToggle("Auto-hide on-screen controls", keyPath: \.autoHideOnScreenControls)
                                optionalNumber("Controller opacity", keyPath: \.onScreenControllerOpacity, choices: [0.25, 0.5, 0.75, 1], unit: "%", factor: 100)
                                optionalToggle("Performance overlay", keyPath: \.showPerformanceOverlay)
                                optionalToggle("Recover interrupted streams", keyPath: \.autoRecoverStream)
                                optionalToggle("External display", keyPath: \.useExternalDisplay)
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
                case .profile(let id, _):
                    draft = settings.profiles.first { $0.id == id }?.values ?? StreamOverride()
                case .host(let uuid, _):
                    draft = settings.hostOverride(for: uuid)
                case .game(let hostUuid, let appId, _):
                    draft = settings.gameOverride(hostUuid: hostUuid, appId: appId)
                }
            }
        }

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

    private func optionalToggle(_ title: LocalizedStringKey, keyPath: WritableKeyPath<StreamOverride, Bool?>) -> some View {
        overrideRow(title) {
            Picker(title, selection: Binding(get: { draft[keyPath: keyPath] }, set: { draft[keyPath: keyPath] = $0 })) {
                Text("Inherit").tag(Bool?.none)
                Text("On").tag(Bool?.some(true))
                Text("Off").tag(Bool?.some(false))
            }.tint(NightjarTheme.moonInk)
        }
    }

    private func optionalNumber(_ title: LocalizedStringKey, keyPath: WritableKeyPath<StreamOverride, Double?>, choices: [Double], unit: String = "", factor: Double = 1) -> some View {
        let options = Array(Set(choices + [draft[keyPath: keyPath]].compactMap { $0 })).sorted()
        return overrideRow(title) {
            Picker(title, selection: Binding(get: { draft[keyPath: keyPath] }, set: { draft[keyPath: keyPath] = $0 })) {
                Text("Inherit").tag(Double?.none)
                ForEach(options, id: \.self) { value in Text((value * factor).formatted() + unit).tag(Double?.some(value)) }
            }.tint(NightjarTheme.moonInk)
        }
    }

    private func optionalChoice<T: Hashable>(_ title: LocalizedStringKey, keyPath: WritableKeyPath<StreamOverride, T?>, choices: [T], label: @escaping (T) -> LocalizedStringKey) -> some View {
        overrideRow(title) {
            Picker(title, selection: Binding(get: { draft[keyPath: keyPath] }, set: { draft[keyPath: keyPath] = $0 })) {
                Text("Inherit").tag(T?.none)
                ForEach(choices, id: \.self) { value in Text(label(value)).tag(T?.some(value)) }
            }.tint(NightjarTheme.moonInk)
        }
    }

    private func save() {
        switch scope {
        case .profile(let id, _):
            settings.setProfileValues(draft, id: id)
        case .host(let uuid, _):
            settings.setHostOverride(draft, for: uuid)
        case .game(let hostUuid, let appId, _):
            settings.setGameOverride(draft, hostUuid: hostUuid, appId: appId)
        }
    }
}
