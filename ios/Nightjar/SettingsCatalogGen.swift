// Generated from protocol/policy/settings.toml by scripts/generate-settings.py.
// Do not edit by hand. Existing iOS storage keys and defaults are preserved.

import SwiftUI

enum NetworkGrace: Int, CaseIterable, Identifiable, Codable {
    case off = 0
    case seconds15 = 15
    case seconds20 = 20
    case seconds30 = 30
    case seconds60 = 60
    var id: Int { rawValue }
    var label: LocalizedStringKey { self == .off ? "Off" : "\(rawValue) s" }
    // Off preserves the existing iOS extra grace; policy treats it as the normal timeout.
    var milliseconds: UInt32 { self == .off ? 3000 : UInt32(rawValue * 1000) }
}

enum SettingsCatalogGen {
    static let resolution = SettingsPreference<StreamResolution>(key: "nightjar.stream.resolution", defaultValue: .fhd1080)
    static let frameRate = SettingsPreference<StreamFrameRate>(key: "nightjar.stream.fps", defaultValue: .fps60)
    static let bitrateMbps = SettingsNumberPreference(key: "nightjar.stream.bitrate_mbps", defaultValue: 20.0, range: 5.0...150.0, step: 5.0)
    static let codec = SettingsPreference<StreamCodec>(key: "nightjar.stream.codec", defaultValue: .auto)
    static let hdrEnabled = SettingsPreference<Bool>(key: "nightjar.stream.hdr", defaultValue: false)
    static let muteAudioByDefault = SettingsPreference<Bool>(key: "nightjar.audio.mute_default", defaultValue: false)
    static let playAudioOnPC = SettingsPreference<Bool>(key: "nightjar.audio.play_on_pc", defaultValue: false)
    static let trackpadSensitivity = SettingsNumberPreference(key: "nightjar.controls.trackpad_sensitivity", defaultValue: 1.4, range: 0.5...3.0, step: 0.1)
    static let invertScroll = SettingsPreference<Bool>(key: "nightjar.controls.invert_scroll", defaultValue: false)
    static let onScreenController = SettingsPreference<Bool>(key: "nightjar.controls.on_screen_controller", defaultValue: false)
    static let onScreenControllerOpacity = SettingsNumberPreference(key: "nightjar.controls.on_screen_controller_opacity", defaultValue: 0.75, range: 0.25...1.0, step: 0.05)
    static let showPerformanceOverlay = SettingsPreference<Bool>(key: "nightjar.video.performance_overlay", defaultValue: false)
    static let autoRecoverStream = SettingsPreference<Bool>(key: "nightjar.stream.auto_recover", defaultValue: true)
    static let touchMode = SettingsPreference<TouchMode>(key: "nightjar.controls.touch_mode", defaultValue: .trackpad)
    static let enableHaptics = SettingsPreference<Bool>(key: "nightjar.controls.haptics", defaultValue: true)
    static let yuv444 = SettingsPreference<Bool>(key: "nightjar.video.yuv444", defaultValue: false)
    static let scaleMode = SettingsPreference<StreamScaleMode>(key: "nightjar.video.scale_mode", defaultValue: .fit)
    static let sharpness = SettingsPreference<StreamSharpness>(key: "nightjar.video.sharpness", defaultValue: .off)
    static let audioLayout = SettingsPreference<AudioLayout>(key: "nightjar.audio.layout", defaultValue: .stereo)
    static let useExternalDisplay = SettingsPreference<Bool>(key: "nightjar.video.external_display", defaultValue: true)
    static let streamOrientation = SettingsPreference<StreamOrientationMode>(key: "nightjar.video.orientation", defaultValue: .auto)
    static let stickDeadzonePercent = SettingsNumberPreference(key: "nightjar.controls.stick_deadzone", defaultValue: 5.0, range: 0.0...30.0, step: 1.0)
    static let mouseSpeedPercent = SettingsNumberPreference(key: "nightjar.controls.mouse_speed", defaultValue: 100.0, range: 25.0...400.0, step: 5.0)
    static let micGainPercent = SettingsNumberPreference(key: "nightjar.audio.mic_gain", defaultValue: 100.0, range: 25.0...400.0, step: 5.0)
    static let micVoiceProcessing = SettingsPreference<Bool>(key: "nightjar.audio.mic_voice_processing", defaultValue: true)
    static let pcKeyboardSizePercent = SettingsNumberPreference(key: "nightjar.keyboard.pc_size", defaultValue: 50.0, range: 30.0...70.0, step: 5.0)
    static let pcKeyboardOpacityPercent = SettingsNumberPreference(key: "nightjar.keyboard.pc_opacity", defaultValue: 90.0, range: 30.0...100.0, step: 5.0)
    static let overlayPosition = SettingsPreference<OverlayPosition>(key: "nightjar.stream.overlay_position", defaultValue: .topLeft)
    static let controlCenterScale = SettingsPreference<ControlCenterScale>(key: "nightjar.stream.control_center_scale", defaultValue: .auto)
    static let triggerDeadzonePercent = SettingsNumberPreference(key: "nightjar.controls.trigger_deadzone", defaultValue: 2.0, range: 0.0...30.0, step: 1.0)
    static let flipFaceButtons = SettingsPreference<Bool>(key: "nightjar.controls.flip_face_buttons", defaultValue: false)
    static let gamepadQuitCombo = SettingsPreference<GamepadQuitCombo>(key: "nightjar.controls.gamepad_quit_combo", defaultValue: .off)
    static let vibrateOnScreenControls = SettingsPreference<Bool>(key: "nightjar.controls.osc_vibrate", defaultValue: true)
    static let autoHideOnScreenControls = SettingsPreference<Bool>(key: "nightjar.controls.osc_auto_hide", defaultValue: true)
    static let themeMode = SettingsPreference<AppThemeMode>(key: "nightjar.app.theme", defaultValue: .system)
    static let startScreen = SettingsPreference<StartScreenMode>(key: "nightjar.app.start_screen", defaultValue: .auto)
    static let homeViewLayout = SettingsPreference<HomeViewLayout>(key: "nightjar.home.view_layout", defaultValue: .grid)
    static let homeGroup = SettingsPreference<HomeGrouping>(key: "nightjar.home.group", defaultValue: .none)
    static let homeSort = SettingsPreference<HomeSorting>(key: "nightjar.home.sort", defaultValue: .title)
    static let homeOrder = SettingsPreference<HomeOrdering>(key: "nightjar.home.order", defaultValue: .ascending)
    static let homeCardSize = SettingsPreference<HomeCardSize>(key: "nightjar.home.card_size", defaultValue: .medium)
    static let homeSetupCardDismissed = SettingsPreference<Bool>(key: "nightjar.home.setup_dismissed", defaultValue: false)
    static let settingsMoreExpanded = SettingsPreference<Bool>(key: "nightjar.settings.more_expanded", defaultValue: false)
    static let consoleHomeEnabled = SettingsPreference<Bool>(key: "nightjar.home.console_enabled", defaultValue: true, help: "Shows a featured game and shelves for recent and favorite games. Turn it off to go straight to the library.")
    static let automaticBitrate = SettingsPreference<Bool>(key: "nightjar.video.automatic_bitrate", defaultValue: false, help: "Chooses a starting bitrate for the resolution and frame rate. Turn it off to choose a fixed rate for your connection.")
    static let fullColorRange = SettingsPreference<Bool>(key: "nightjar.video.full_range", defaultValue: false, help: "Requests the full video color range. Change this only when the PC and display are configured for matching levels.")
    static let sdrTenBit = SettingsPreference<Bool>(key: "nightjar.video.sdr_ten_bit", defaultValue: false, help: "Reduces color banding in SDR with a 10-bit HEVC or AV1 stream. Leave it off if the PC or decoder cannot supply 10-bit video.")
    static let networkGrace = SettingsPreference<NetworkGrace>(key: "nightjar.stream.network_grace", defaultValue: .off, help: "Keeps the session alive through a longer network interruption. A longer wait delays reporting a connection that is gone.")
}

extension SettingsStore {
    /// Resets global preferences; paired PCs, PIN lock and per-PC/game overrides are retained.
    func resetDefaults() {
        resolution = SettingsCatalogGen.resolution.defaultValue
        frameRate = SettingsCatalogGen.frameRate.defaultValue
        bitrateMbps = SettingsCatalogGen.bitrateMbps.defaultValue
        codec = SettingsCatalogGen.codec.defaultValue
        hdrEnabled = SettingsCatalogGen.hdrEnabled.defaultValue
        muteAudioByDefault = SettingsCatalogGen.muteAudioByDefault.defaultValue
        playAudioOnPC = SettingsCatalogGen.playAudioOnPC.defaultValue
        trackpadSensitivity = SettingsCatalogGen.trackpadSensitivity.defaultValue
        invertScroll = SettingsCatalogGen.invertScroll.defaultValue
        onScreenController = SettingsCatalogGen.onScreenController.defaultValue
        onScreenControllerOpacity = SettingsCatalogGen.onScreenControllerOpacity.defaultValue
        showPerformanceOverlay = SettingsCatalogGen.showPerformanceOverlay.defaultValue
        autoRecoverStream = SettingsCatalogGen.autoRecoverStream.defaultValue
        touchMode = SettingsCatalogGen.touchMode.defaultValue
        enableHaptics = SettingsCatalogGen.enableHaptics.defaultValue
        yuv444 = SettingsCatalogGen.yuv444.defaultValue
        scaleMode = SettingsCatalogGen.scaleMode.defaultValue
        sharpness = SettingsCatalogGen.sharpness.defaultValue
        audioLayout = SettingsCatalogGen.audioLayout.defaultValue
        useExternalDisplay = SettingsCatalogGen.useExternalDisplay.defaultValue
        streamOrientation = SettingsCatalogGen.streamOrientation.defaultValue
        stickDeadzonePercent = SettingsCatalogGen.stickDeadzonePercent.defaultValue
        mouseSpeedPercent = SettingsCatalogGen.mouseSpeedPercent.defaultValue
        micGainPercent = SettingsCatalogGen.micGainPercent.defaultValue
        micVoiceProcessing = SettingsCatalogGen.micVoiceProcessing.defaultValue
        pcKeyboardSizePercent = SettingsCatalogGen.pcKeyboardSizePercent.defaultValue
        pcKeyboardOpacityPercent = SettingsCatalogGen.pcKeyboardOpacityPercent.defaultValue
        overlayPosition = SettingsCatalogGen.overlayPosition.defaultValue
        controlCenterScale = SettingsCatalogGen.controlCenterScale.defaultValue
        triggerDeadzonePercent = SettingsCatalogGen.triggerDeadzonePercent.defaultValue
        flipFaceButtons = SettingsCatalogGen.flipFaceButtons.defaultValue
        gamepadQuitCombo = SettingsCatalogGen.gamepadQuitCombo.defaultValue
        vibrateOnScreenControls = SettingsCatalogGen.vibrateOnScreenControls.defaultValue
        autoHideOnScreenControls = SettingsCatalogGen.autoHideOnScreenControls.defaultValue
        themeMode = SettingsCatalogGen.themeMode.defaultValue
        startScreen = SettingsCatalogGen.startScreen.defaultValue
        homeViewLayout = SettingsCatalogGen.homeViewLayout.defaultValue
        homeGroup = SettingsCatalogGen.homeGroup.defaultValue
        homeSort = SettingsCatalogGen.homeSort.defaultValue
        homeOrder = SettingsCatalogGen.homeOrder.defaultValue
        homeCardSize = SettingsCatalogGen.homeCardSize.defaultValue
        consoleHomeEnabled = SettingsCatalogGen.consoleHomeEnabled.defaultValue
        automaticBitrate = SettingsCatalogGen.automaticBitrate.defaultValue
        fullColorRange = SettingsCatalogGen.fullColorRange.defaultValue
        sdrTenBit = SettingsCatalogGen.sdrTenBit.defaultValue
        networkGrace = SettingsCatalogGen.networkGrace.defaultValue
    }
}
